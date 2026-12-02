#!/bin/bash
# ============================================================
#  yt2mp3 - full pipeline
#
#  bash run_pipeline.sh                  # urls -> download -> transcribe -> clean -> trim -> review
#  open review_<output>/index.html       # listen to the repeated / silent parts it found
#  bash run_pipeline.sh apply R01,S02    # cut the items you picked
#  bash run_pipeline.sh finish           # compress (+ export transcripts if EXPORT_DIR is set)
#
#  bash run_pipeline.sh <step>           # one step: urls download transcribe clean trim review
#                                        #           compress export status
# ============================================================

# --- 可修改参数 / Settings ---
SOURCE_URL=""                   # 频道或播放列表地址；留空则直接用 INPUT_FILE 里的链接
TABS="videos,streams,shorts"    # 频道要包含的标签页
INPUT_FILE="input.txt"          # 链接列表 / URL list (urls 步骤会写入它)
OUTPUT_DIR="output"             # MP3 输出目录 / where the MP3s go
COOKIES_FROM_BROWSER="safari"   # 从浏览器读取 cookies (chrome/edge/firefox/...)，留空则用 cookies.txt
DL_THREADS="3"                  # 下载并发数
LANGUAGE="zh"                   # 转写语言，留空自动识别
ZH_VARIANT="simp"               # 中文字形: auto / trad / simp
PROMPT=""                       # 转写引导词（人名、术语），可减少同音字
TR_THREADS="3"                  # 转写并发进程数
TRIM_MIN="8"                    # 片尾短于这么多秒就不裁
COMPRESS_KBPS="64"              # 压缩码率，单声道
BACKUP_DIR="_untrimmed_backup"  # 裁剪前的原文件备份位置
EXPORT_DIR=""                   # 设了就把歌词导出成 Markdown 文字稿到这里
EXPORT_TITLE="Transcripts"      # 文字稿标题
# -----------------------------

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# Personal overrides (not committed): local/run_pipeline.conf, same variable names as above
[ -f "${SCRIPT_DIR}/local/run_pipeline.conf" ] && . "${SCRIPT_DIR}/local/run_pipeline.conf"

PY="${SCRIPT_DIR}/venv/bin/python3"
[ -x "${PY}" ] || PY="python3"
SMALL_DIR="${OUTPUT_DIR}_small"
REVIEW_DIR="review_$(basename "${OUTPUT_DIR}")"
cd "${SCRIPT_DIR}" || exit 1
set -e

cookie_args() {
    if [ -n "${COOKIES_FROM_BROWSER}" ]; then echo "-b ${COOKIES_FROM_BROWSER}"; else echo "-c cookies.txt"; fi
}

step_urls() {
    if [ -z "${SOURCE_URL}" ]; then
        echo "== urls skipped (SOURCE_URL is empty; using ${INPUT_FILE} as is)"
        return
    fi
    echo "== urls: ${SOURCE_URL} -> ${INPUT_FILE}"
    # shellcheck disable=SC2046
    "${PY}" get_channel_urls.py "${SOURCE_URL}" -o "${INPUT_FILE}" --tabs "${TABS}" $(cookie_args)
}

step_download() {
    echo "== download -> ${OUTPUT_DIR} (videos already in ${OUTPUT_DIR}/.archive.txt are skipped)"
    [ -s "${INPUT_FILE}" ] || { echo "no URLs in ${INPUT_FILE}; set SOURCE_URL or fill the file"; exit 1; }
    # --keep-intermediate: leftover video/thumbnail files are moved aside below instead of
    # deleted one by one, which some sandboxes block when there are hundreds of them
    # shellcheck disable=SC2046
    "${PY}" yt2mp3.py "${INPUT_FILE}" -o "${OUTPUT_DIR}" -t "${DL_THREADS}" --keep-intermediate $(cookie_args) || true
    local junk="${TMPDIR:-/tmp}/yt2mp3_leftovers"
    mkdir -p "${junk}"
    find "${OUTPUT_DIR}" -maxdepth 1 -type f ! -name '*.mp3' ! -name '.archive.txt' -exec mv {} "${junk}/" \;
    find "${OUTPUT_DIR}" -maxdepth 1 -mindepth 1 -type d -exec mv {} "${junk}/" \;
    "${PY}" - "${OUTPUT_DIR}" "${INPUT_FILE}" <<'EOF'
import glob, os, re, sys
from mutagen.mp3 import MP3
from mutagen.id3 import ID3
out, urls = sys.argv[1], sys.argv[2]
want = len(set(re.findall(r"v=([\w-]{11})", open(urls).read())))
files = glob.glob(os.path.join(out, "*.mp3"))
bad = [f for f in files if not (MP3(f, ID3=ID3).tags and MP3(f, ID3=ID3).tags.get("TALB"))]
print(f"   {len(files)} MP3s for {want} URLs" + (f"; {len(bad)} with incomplete tags:" if bad else ""))
for f in bad:
    print("     ", os.path.basename(f))
if bad or len(files) < want:
    print("   Run 'bash run_pipeline.sh download' again to fetch the rest"
          + (" (delete the incomplete files first)." if bad else "."))
EOF
}

step_transcribe() {
    echo "== transcribe (files that already have lyrics are skipped)"
    local args=("${OUTPUT_DIR}" -t "${TR_THREADS}" --zh-variant "${ZH_VARIANT}")
    [ -n "${LANGUAGE}" ] && args+=(-l "${LANGUAGE}")
    [ -n "${PROMPT}" ] && args+=(--prompt "${PROMPT}")
    "${PY}" transcribe.py "${args[@]}"
}

step_clean() {
    echo "== clean lyrics (Whisper filler, spoken adverts)"
    "${PY}" strip_ads.py "${OUTPUT_DIR}"
}

step_trim() {
    echo "== trim tails (trailing silence, outro after the last sentence)"
    "${PY}" trim_tail.py "${OUTPUT_DIR}" --min-trim "${TRIM_MIN}" --backup "${BACKUP_DIR}"
}

step_review() {
    echo "== find repeated audio and silence"
    "${PY}" find_repeats.py "${OUTPUT_DIR}" "${REVIEW_DIR}"
    echo
    echo "Listen to the samples in ${REVIEW_DIR}/index.html, then:"
    echo "  bash run_pipeline.sh apply R01,S02     # the IDs you want gone"
    echo "  bash run_pipeline.sh finish"
}

step_apply() {
    [ -n "$1" ] || { echo "usage: bash run_pipeline.sh apply R01,S02"; exit 1; }
    [ -f "${REVIEW_DIR}/report.json" ] || { echo "no ${REVIEW_DIR}/report.json: run 'review' first (each report can be applied once)"; exit 1; }
    echo "== remove $1"
    "${PY}" find_repeats.py "${OUTPUT_DIR}" "${REVIEW_DIR}" --apply "$1" --backup "${BACKUP_DIR}"
    echo "   Cutting again? Run 'review' first: timings have shifted."
}

step_compress() {
    echo "== compress to ${COMPRESS_KBPS} kbps mono -> ${SMALL_DIR}"
    "${PY}" compress.py "${OUTPUT_DIR}" -o "${SMALL_DIR}" -b "${COMPRESS_KBPS}"
}

step_export() {
    [ -n "${EXPORT_DIR}" ] || { echo "== export skipped (EXPORT_DIR is empty)"; return; }
    echo "== export transcripts -> ${EXPORT_DIR}"
    "${PY}" export_transcripts.py "${OUTPUT_DIR}" "${EXPORT_DIR}" --course "${EXPORT_TITLE}"
}

step_status() {
    "${PY}" - "${OUTPUT_DIR}" "${SMALL_DIR}" "${BACKUP_DIR}" "${REVIEW_DIR}" <<'EOF'
import glob, os, sys
from mutagen.mp3 import MP3
from mutagen.id3 import ID3
out, small, backup, review = sys.argv[1:]
files = sorted(glob.glob(os.path.join(out, "*.mp3")))
lyr = sum(1 for f in files if MP3(f, ID3=ID3).tags.getall("USLT"))
hours = sum(MP3(f).info.length for f in files) / 3600
print(f"{out}: {len(files)} MP3s, {hours:.1f} h, {lyr} with lyrics")
print(f"{small}: {len(glob.glob(os.path.join(small, '*.mp3')))} MP3s")
print(f"{backup}/{os.path.basename(out)}: {len(glob.glob(os.path.join(backup, os.path.basename(out), '*.mp3')))} originals kept")
state = "pending (not applied)" if os.path.exists(os.path.join(review, "report.json")) else \
        "applied" if os.path.exists(os.path.join(review, "report.applied.json")) else "none"
print(f"{review}: {state}")
EOF
}

case "${1:-all}" in
    all)        step_urls; step_download; step_transcribe; step_clean; step_trim; step_review ;;
    finish)     step_compress; step_export ;;
    apply)      step_apply "$2" ;;
    urls|download|transcribe|clean|trim|review|compress|export|status) "step_$1" ;;
    *) sed -n '2,12p' "$0"; exit 1 ;;
esac
