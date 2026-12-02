# yt2mp3

[中文版](README_zh.md)

Turn a YouTube channel or playlist into a clean, listenable audio library: one MP3 per video, with cover art, metadata and time-synced lyrics embedded, transcribed locally when there are no subtitles, with silent tails, outro music and recurring jingles cut out.

## Why yt2mp3?

- **One command, whole channel or playlist** — every video, live and short on a channel, or every entry of a playlist, duplicates removed
- **Music-ready files** — title, artist, album, year, cover art and time-synced lyrics (LRC) live inside each MP3; no sidecar files
- **Lyrics even without subtitles** — Whisper runs locally on Apple Silicon; even subtitles burned into the picture can be read with OCR
- **Clean, not just converted** — drops lines Whisper invents over music, trims silent and musical tails, and finds jingles or promos repeated across episodes so you can listen and cut them
- **Safe by default** — every step that changes audio backs up the original first and verifies the result; nothing is cut until you choose it
- **Resumable** — already-downloaded videos and already-transcribed files are skipped on every rerun
- **Smaller copies** — 64 kbps mono versions with every tag preserved

## The Pipeline

```
 channel / playlist URL
        │
  urls ─────────── get_channel_urls.py   every video, live and short; duplicates dropped
        │
  download ─────── yt2mp3.py             MP3 + title/artist/album/year/cover + subtitles as lyrics
        │
  transcribe ───── transcribe.py         Whisper for files still without lyrics
        │
  clean ────────── strip_ads.py          remove Whisper filler and spoken adverts from lyrics
        │
  trim ─────────── trim_tail.py          cut trailing silence and outro music
        │
  review ───────── find_repeats.py       find repeated jingles / promos and silences → listen page
        │
  apply <ids> ──── find_repeats.py       cut the ones you picked, anywhere in the file
        │
  finish ───────── compress.py           64 kbps mono copies
                   export_transcripts.py Markdown transcripts (optional)
```

`run_pipeline.sh` runs all of it. Put your settings in `local/run_pipeline.conf` (git-ignored) or edit the top of the script:

```bash
SOURCE_URL="https://www.youtube.com/@SomeChannel"   # or a playlist / watch?v=..&list=..
OUTPUT_DIR="my_channel"
COOKIES_FROM_BROWSER="chrome"
```

Then:

```bash
bash run_pipeline.sh                  # urls → download → transcribe → clean → trim → review
open review_my_channel/index.html     # listen to every repeated / silent part it found
bash run_pipeline.sh apply R01,R02,S01   # cut the ones you don't want
bash run_pipeline.sh finish           # compress (+ export transcripts if EXPORT_DIR is set)
bash run_pipeline.sh status           # how many files, lyrics, backups, review state
```

Every step also runs on its own (`bash run_pipeline.sh download`, `... transcribe`, `... trim`, ...), so you can rerun just the one that failed. Leave `SOURCE_URL` empty to download a hand-made list in `input.txt` instead.

### What each step does

| Step | What it does | Changes audio? |
|---|---|---|
| urls | Lists every video of a channel (Videos, Live and Shorts tabs, choose with `TABS`) or a playlist; the same video listed twice is written once | — |
| download | One MP3 per video; title, artist, album, year, cover art, and subtitles as synced lyrics. Prints how many MP3s you got for how many URLs | new files |
| transcribe | Whisper (MLX) for every file without lyrics; long sentences split at punctuation | lyrics only |
| clean | Drops stock subtitle credits and other lines Whisper invents over music or silence, a word looped twenty times, and spoken adverts | lyrics only |
| trim | Cuts at the earlier of a silence running to the end, or the point after the last real sentence when only music follows | yes, backed up |
| review | Fingerprints every episode and cross-correlates every pair, so a jingle or promo is found even when mixed slightly differently each time; also lists silent heads, tails and gaps. Writes `review_<output>/index.html` with a short sample of each item | — |
| apply | Cuts the chosen items from every episode they occur in, at any position, shifting lyric timestamps to match | yes, backed up |
| finish | `compress.py` → `<output>_small/`; `export_transcripts.py` → one Markdown file per episode + `index.md` | new files |

Cuts are lossless (`-c copy`); tags, cover and lyrics are kept. Originals go to `_untrimmed_backup/<output>/` before the first change, so a bad cut can always be undone by copying them back.

## Installation

Requirements: macOS on Apple Silicon (for Whisper on Metal), Python 3.12, ffmpeg, deno, and a browser logged in to YouTube.

```bash
git clone https://github.com/YuyaoGe/yt2mp3.git
cd yt2mp3

brew install python@3.12 ffmpeg deno
python3.12 -m venv venv
source venv/bin/activate
pip install -r requirements.txt

mkdir -p local
echo 'COOKIES_FROM_BROWSER="chrome"' > local/run_pipeline.conf   # the browser you use for YouTube
```

The first transcription downloads the Whisper weights (~1.6 GB for `turbo`) into `~/.cache/huggingface`. On first run macOS may ask for Keychain access so the browser's cookies can be read; allow it.

### Moving to a new machine

The repository holds code and docs only. Your own pieces live outside it and are git-ignored on purpose:

| Keep yourself | Where | Needed? |
|---|---|---|
| Settings | `local/*.conf` | Copy over, or recreate in a minute |
| Downloaded audio | your output folders | Only if you want the files |
| Download records | `<output>/.archive.txt` | Copy with the audio so reruns skip what you have |
| Cookies | `cookies.txt` | No; read them from the browser instead |

## Tips and gotchas

- **Read cookies from the browser, not a file.** A `cookies.txt` export is a frozen session; after a few dozen videos YouTube rotates it and every request fails with "Sign in to confirm you're not a bot". `-b chrome` / `-b edge` stays fresh because the browser keeps renewing the session. Three download threads are fine.
- **"The page needs to be reloaded" / JS challenge errors** mean yt-dlp is out of date: `pip install -U "yt-dlp[default]"`.
- **Format 18 over HLS.** Some videos have no audio-only stream; the downloader then takes format 18 (one 360p file with AAC audio) instead of hundreds of HLS fragments.
- **Incomplete files.** If a download is interrupted while tags are written, the MP3 exists but lacks an album tag and is not in the archive. The download step lists these; delete them and run `download` again.
- **Sandboxes that limit deletions.** The pipeline passes `--keep-intermediate` and moves leftover video/thumbnail files to `$TMPDIR/yt2mp3_leftovers` instead of deleting them one by one.
- **Prompt and script.** `PROMPT` steers spelling and also script: a prompt in Traditional Chinese yields Traditional output. Keep it consistent with `ZH_VARIANT`. A prompt can also tempt Whisper to hallucinate a stock subtitle credit over an intro; `clean` removes those.
- **Simplified Chinese** uses OpenCC `t2s` (glyphs only), so mainland wording is never "corrected" into Taiwan wording. Already-embedded lyrics convert without re-transcribing: `python3 transcribe.py out/ --zh-variant simp --convert-only`.
- **Review before you cut.** A repeat found in only two episodes may be real speech that happens to match; listen to every sample. `apply` refuses any span far longer than its sample, checks the decoded length of each result before replacing the original, and renames the report to `report.applied.json` so it cannot be applied twice. To cut more, run `review` again first: timings have shifted.
- **If `apply` is interrupted,** copy the originals back from `_untrimmed_backup/<output>/`, run `review`, then `apply` again. Rerunning on half-cut files would cut twice.
- **Silent videos with burned-in subtitles** — `python3 burnin_subs.py video.mp4 "out/episode.mp3"` reads the subtitles with macOS Vision (no install) and embeds them as lyrics.

## The tools one by one

```bash
# Links: channel (all tabs), one tab, a playlist, skipping links you already have
python3 get_channel_urls.py https://www.youtube.com/@Name -b chrome -o urls.txt
python3 get_channel_urls.py https://www.youtube.com/@Name --tabs videos -n 50
python3 get_channel_urls.py "https://www.youtube.com/watch?v=xxx&list=PLxxx" -b chrome
python3 get_channel_urls.py https://www.youtube.com/@Name --skip old_urls.txt -o new.txt

# Download
python3 yt2mp3.py urls.txt -b chrome -o out/ -t 3
python3 yt2mp3.py urls.txt -b chrome -q 320 -f m4a --no-lyrics
python3 yt2mp3.py urls.txt -c cookies.txt --proxy socks5://127.0.0.1:1080 --sleep 10

# Transcribe and clean
python3 transcribe.py out/ -l zh --zh-variant simp -t 3 --prompt "names, terms"
python3 strip_ads.py out/ --dry-run

# Trim, review, cut
python3 trim_tail.py out/ --dry-run
python3 trim_tail.py out/ --min-trim 8 --backup _untrimmed_backup
python3 find_repeats.py out/ review_out/
python3 find_repeats.py out/ review_out/ --apply R01,S02 --backup _untrimmed_backup

# Finish
python3 compress.py out/ -o out_small/ -b 64
python3 export_transcripts.py out/ transcripts/ --course "Title" \
    --speaker "Default speaker" --speaker-map "8,9=Guest" --title-map "3=Better title"

# Audio from elsewhere
python3 organize.py "~/Downloads/Some Course" -o "library/Some Course" -a "Some Course" --dry-run
python3 make_cover.py "Album title" -s "Author" -o cover.jpg
```

Every script has `--help` with its full option list. Anything that writes to audio has `--dry-run` or a `--backup` option.

## Project structure

```
yt2mp3/
├── run_pipeline.sh       # The whole pipeline (urls … finish, status)
├── get_channel_urls.py   # Channel / playlist → URL list
├── yt2mp3.py             # Download & convert, embed tags, cover, lyrics
├── transcribe.py         # Whisper → LRC → ID3; filler filter used by other tools
├── strip_ads.py          # Remove filler / adverts from embedded lyrics
├── trim_tail.py          # Cut silent / musical tails
├── find_repeats.py       # Find repeats & silence, review page, --apply to cut
├── compress.py           # Smaller copies, all tags kept
├── export_transcripts.py # Lyrics → Markdown transcripts + index
├── burnin_subs.py        # Lyrics from burned-in subtitles (OCR)
├── ocr_frames.swift      # macOS Vision helper for burnin_subs.py
├── organize.py           # Tidy a folder of audio into a library
├── make_cover.py         # Typographic cover for audio without artwork
├── run_get_urls.sh       # Older single-step wrappers, kept for
├── run_download.sh       #   people who prefer to run one stage
├── run_transcribe.sh     #   at a time; settings at the top
└── local/                # Your settings (*.conf), git-ignored
```

The `run_*.sh` single-step scripts each read `local/<script>.conf` the same way.

## What gets embedded

| Tag | Source |
|-----|--------|
| Title | Video title |
| Artist, Album | Channel name |
| Year | Upload date |
| Cover art | Video thumbnail |
| Lyrics (`USLT`) | YouTube subtitles, Whisper, or OCR; time-synced LRC |

## License

MIT
