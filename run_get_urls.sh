#!/bin/bash
# ============================================================
# YouTube 频道视频链接提取脚本
# 修改下方参数后运行: bash run_get_urls.sh
# ============================================================

# --- 可修改参数 ---
CHANNEL_URL="https://www.youtube.com/@ChannelName"   # 频道地址，也可以是播放列表 (playlist?list=... 或带 &list= 的视频链接)
OUTPUT_FILE="channel_urls.txt"                        # 输出文件名
COOKIES_FROM_BROWSER="safari"                            # 从浏览器读取 cookies (safari/chrome/firefox/edge/brave/opera/chromium)
                                                         # 留空则使用 COOKIES_FILE
COOKIES_FILE="cookies.txt"                               # Netscape 格式 cookies 文件 (仅在 COOKIES_FROM_BROWSER 为空时使用)
MAX_COUNT="0"                                         # 最多提取视频数 (0 = 全部)
TABS="videos,streams,shorts"                         # 频道要包含的标签页 (播放列表忽略此项)
PROXY=""                                              # 代理地址，留空则不使用 (例: socks5://127.0.0.1:1080)
# ------------------

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# Personal overrides (not committed): local/run_get_urls.conf, same variable names as above
[ -f "${SCRIPT_DIR}/local/run_get_urls.conf" ] && . "${SCRIPT_DIR}/local/run_get_urls.conf"
PYTHON="${SCRIPT_DIR}/venv/bin/python3.12"
SCRIPT="${SCRIPT_DIR}/get_channel_urls.py"

echo "========================================"
echo "  YouTube Channel URL Extractor"
echo "========================================"
echo "  Channel:   ${CHANNEL_URL}"
echo "  Output:    ${OUTPUT_FILE}"
if [ -n "${COOKIES_FROM_BROWSER}" ]; then
    echo "  Cookies:   ${COOKIES_FROM_BROWSER} browser"
else
    echo "  Cookies:   ${COOKIES_FILE}"
fi
[ "${MAX_COUNT}" != "0" ] && echo "  Max count: ${MAX_COUNT}"
[ -n "${PROXY}" ]         && echo "  Proxy:     ${PROXY}"
echo "========================================"
echo ""

# 构建参数
ARGS=("${CHANNEL_URL}")
ARGS+=(-o "${SCRIPT_DIR}/${OUTPUT_FILE}")
if [ -n "${COOKIES_FROM_BROWSER}" ]; then
    ARGS+=(-b "${COOKIES_FROM_BROWSER}")
else
    ARGS+=(-c "${SCRIPT_DIR}/${COOKIES_FILE}")
fi

[ "${MAX_COUNT}" != "0" ] && ARGS+=(-n "${MAX_COUNT}")
[ -n "${TABS}" ]         && ARGS+=(--tabs "${TABS}")
[ -n "${PROXY}" ]         && ARGS+=(--proxy "${PROXY}")

"${PYTHON}" "${SCRIPT}" "${ARGS[@]}"
