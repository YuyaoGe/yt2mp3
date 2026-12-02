# yt2mp3

[English](README.md)

把一个 YouTube 频道或播放列表变成一套干净、能直接听的音频库：每个视频一个 MP3，封面、元数据、逐句同步歌词都嵌在文件里；没有字幕就在本地转写；结尾的静音、片尾音乐，以及每集重复出现的片头片尾曲都能剪掉。

## 为什么选择 yt2mp3？

- **一条命令搞定整个频道或播放列表** —— 频道的视频、直播、Shorts 全部收齐，播放列表里重复的条目自动去重
- **开箱即听** —— 标题、作者、专辑、年份、封面、同步歌词（LRC）都写在 MP3 里，不需要额外的伴生文件
- **没有字幕也有歌词** —— 在 Apple Silicon 上本地跑 Whisper；连印在画面上的硬字幕也能用 OCR 读出来
- **不只是转格式，还会清理** —— 删掉 Whisper 在音乐上编出来的行，裁掉静音和音乐片尾，找出各集重复出现的片头片尾曲和插播推广，试听后再决定删不删
- **默认安全** —— 每个会改动音频的步骤都先备份原文件、剪完再校验；你没选的东西一律不动
- **可断点续跑** —— 已下载的视频、已转写的文件，重跑时自动跳过
- **小体积副本** —— 64 kbps 单声道，标签全部保留

## 流水线

```
 频道 / 播放列表地址
        │
  urls ─────────── get_channel_urls.py   列出全部视频、直播、Shorts；去重
        │
  download ─────── yt2mp3.py             MP3 + 标题/作者/专辑/年份/封面 + 字幕转歌词
        │
  transcribe ───── transcribe.py         对还没有歌词的文件跑 Whisper
        │
  clean ────────── strip_ads.py          删掉歌词里的 Whisper 填充行和口播广告
        │
  trim ─────────── trim_tail.py          裁掉结尾静音和片尾音乐
        │
  review ───────── find_repeats.py       找出重复的片头片尾曲/推广和静音 → 试听网页
        │
  apply <编号> ─── find_repeats.py       剪掉你选中的，位置不限
        │
  finish ───────── compress.py           64 kbps 单声道副本
                   export_transcripts.py Markdown 文字稿（可选）
```

`run_pipeline.sh` 把这些全部串起来。把你的设置写进 `local/run_pipeline.conf`（不进 git），或者直接改脚本顶部：

```bash
SOURCE_URL="https://www.youtube.com/@SomeChannel"   # 也可以是播放列表，或带 &list= 的视频链接
OUTPUT_DIR="my_channel"
COOKIES_FROM_BROWSER="chrome"
```

然后：

```bash
bash run_pipeline.sh                  # urls → 下载 → 转写 → 清理 → 裁片尾 → 检查
open review_my_channel/index.html     # 逐段试听找到的重复片段和静音
bash run_pipeline.sh apply R01,R02,S01   # 剪掉不要的编号
bash run_pipeline.sh finish           # 压缩；设了 EXPORT_DIR 还会导出文字稿
bash run_pipeline.sh status           # 文件数、歌词、备份、检查报告的状态
```

每一步都能单独跑（`bash run_pipeline.sh download`、`... transcribe`、`... trim` 等），哪一步失败就只重跑那一步。`SOURCE_URL` 留空时，直接下载 `input.txt` 里你自己列的链接。

### 每一步做什么

| 步骤 | 做什么 | 改动音频？ |
|---|---|---|
| urls | 列出频道的全部视频（视频、直播、Shorts 三个标签页，用 `TABS` 选择）或播放列表；同一个视频出现两次只写一次 | — |
| download | 每个视频一个 MP3，带标题、作者、专辑、年份、封面，字幕作为同步歌词。结束时报告"多少个链接下到了多少个 MP3" | 新文件 |
| transcribe | 对还没有歌词的文件跑 Whisper（MLX），长句按标点切短 | 只改歌词 |
| clean | 删掉字幕组署名等 Whisper 在音乐或静音上编出来的行、一个词刷屏的行，以及口播广告 | 只改歌词 |
| trim | 在"一直持续到结尾的静音开始处"和"最后一句真话之后、后面只剩音乐处"两者中取较早的剪断 | 是，先备份 |
| review | 给每集算声学指纹并两两做互相关，所以片头曲或推广即使每次混音略有不同也能找到；同时列出开头、结尾和中途的静音。生成 `review_<输出目录>/index.html`，每项一段短样本 | — |
| apply | 把选中的项从所有出现过的集里剪掉，位置不限，歌词时间轴同步前移 | 是，先备份 |
| finish | `compress.py` → `<输出目录>_small/`；`export_transcripts.py` → 每集一份 Markdown + `index.md` | 新文件 |

剪切都是无损的（`-c copy`），标签、封面、歌词保留。第一次改动前，原文件会复制到 `_untrimmed_backup/<输出目录>/`，剪错了随时可以拷回来。

## 安装

需要：Apple Silicon 的 Mac（Whisper 跑在 Metal 上）、Python 3.12、ffmpeg、deno，以及一个登录了 YouTube 的浏览器。

```bash
git clone https://github.com/YuyaoGe/yt2mp3.git
cd yt2mp3

brew install python@3.12 ffmpeg deno
python3.12 -m venv venv
source venv/bin/activate
pip install -r requirements.txt

mkdir -p local
echo 'COOKIES_FROM_BROWSER="chrome"' > local/run_pipeline.conf   # 你平时看 YouTube 用的浏览器
```

第一次转写会下载 Whisper 权重（`turbo` 约 1.6 GB），缓存在 `~/.cache/huggingface`。第一次运行时 macOS 可能弹窗请求访问钥匙串，用来读取浏览器的 cookies，允许即可。

### 换一台电脑

仓库里只有代码和文档。属于你自己的东西都在仓库之外，并且特意被 git 忽略：

| 自己保管 | 位置 | 是否需要 |
|---|---|---|
| 设置 | `local/*.conf` | 拷过去，或者一分钟重写一份 |
| 下载的音频 | 各输出目录 | 想要这些文件才需要 |
| 下载记录 | `<输出目录>/.archive.txt` | 和音频一起拷，重跑时会跳过已有的 |
| cookies | `cookies.txt` | 不需要，改为从浏览器读取 |

## 经验与注意事项

- **cookies 从浏览器读，不要用导出的文件。** 导出的 `cookies.txt` 是冻结的一份会话，下几十个视频后 YouTube 就会更换会话，之后每个请求都报 "Sign in to confirm you're not a bot"。`-b chrome` / `-b edge` 会一直有效，因为浏览器在持续刷新会话。3 个下载线程没问题。
- **报 "The page needs to be reloaded" 或 JS challenge 错误**，说明 yt-dlp 过旧：`pip install -U "yt-dlp[default]"`。
- **优先格式 18，而不是 HLS。** 有些视频没有单独的音轨，下载器会改选格式 18（单个 360p 文件，自带 AAC 音频），不去拉几百个 HLS 分片。
- **写了一半的文件。** 如果下载在写标签时被打断，MP3 存在但缺专辑标签，也没进下载记录。download 步骤会把它们列出来；删掉后再跑一次 `download`。
- **限制删除次数的沙盒环境。** 流水线会给下载加 `--keep-intermediate`，把残留的视频和缩略图挪到 `$TMPDIR/yt2mp3_leftovers`，而不是一个个删除。
- **引导词和字形。** `PROMPT` 既影响用词也影响字形：用繁体写的引导词会让输出变成繁体，请和 `ZH_VARIANT` 保持一致。引导词还可能让 Whisper 在片头编出一句字幕组署名，`clean` 会删掉。
- **简体转换**用 OpenCC 的 `t2s`（只转字形），不会把大陆用词"改"成台湾用词。已嵌入的歌词不用重新转写就能转换：`python3 transcribe.py out/ --zh-variant simp --convert-only`。
- **剪之前先试听。** 只在两集里出现的重复，可能是碰巧相似的正文，每段样本都要听。`apply` 会拒绝远长于样本的片段、在替换原文件前解码核对每个结果的时长，并把报告改名为 `report.applied.json`，避免同一份报告被执行两次。还要再剪，先重新跑 `review`：时间轴已经变了。
- **`apply` 中途被打断时，** 先从 `_untrimmed_backup/<输出目录>/` 把原文件拷回来，跑 `review`，再 `apply`。直接在剪了一半的文件上重跑会剪两次。
- **无声但有硬字幕的视频** —— `python3 burnin_subs.py video.mp4 "out/那一集.mp3"` 用 macOS 自带的 Vision 识别画面字幕（无需安装），作为歌词嵌入。

## 单独使用各个工具

```bash
# 链接：整个频道（全部标签页）、单个标签页、播放列表、排除已有的链接
python3 get_channel_urls.py https://www.youtube.com/@Name -b chrome -o urls.txt
python3 get_channel_urls.py https://www.youtube.com/@Name --tabs videos -n 50
python3 get_channel_urls.py "https://www.youtube.com/watch?v=xxx&list=PLxxx" -b chrome
python3 get_channel_urls.py https://www.youtube.com/@Name --skip old_urls.txt -o new.txt

# 下载
python3 yt2mp3.py urls.txt -b chrome -o out/ -t 3
python3 yt2mp3.py urls.txt -b chrome -q 320 -f m4a --no-lyrics
python3 yt2mp3.py urls.txt -c cookies.txt --proxy socks5://127.0.0.1:1080 --sleep 10

# 转写和清理
python3 transcribe.py out/ -l zh --zh-variant simp -t 3 --prompt "人名、术语"
python3 strip_ads.py out/ --dry-run

# 裁片尾、检查、剪切
python3 trim_tail.py out/ --dry-run
python3 trim_tail.py out/ --min-trim 8 --backup _untrimmed_backup
python3 find_repeats.py out/ review_out/
python3 find_repeats.py out/ review_out/ --apply R01,S02 --backup _untrimmed_backup

# 收尾
python3 compress.py out/ -o out_small/ -b 64
python3 export_transcripts.py out/ transcripts/ --course "标题" \
    --speaker "默认讲者" --speaker-map "8,9=嘉宾" --title-map "3=更好的标题"

# 其他来源的音频
python3 organize.py "~/Downloads/某某课程" -o "library/某某课程" -a "某某课程" --dry-run
python3 make_cover.py "专辑标题" -s "作者" -o cover.jpg
```

每个脚本都有 `--help` 列出全部选项。凡是会写音频的，都有 `--dry-run` 或 `--backup`。

## 项目结构

```
yt2mp3/
├── run_pipeline.sh       # 整条流水线（urls … finish、status）
├── get_channel_urls.py   # 频道 / 播放列表 → 链接列表
├── yt2mp3.py             # 下载转码，嵌入标签、封面、歌词
├── transcribe.py         # Whisper → LRC → ID3；其他工具共用的填充行过滤
├── strip_ads.py          # 删掉歌词里的填充行和广告
├── trim_tail.py          # 裁掉静音或音乐片尾
├── find_repeats.py       # 找重复和静音，生成试听页，--apply 剪掉
├── compress.py           # 小体积副本，保留全部标签
├── export_transcripts.py # 歌词 → Markdown 文字稿 + 目录
├── burnin_subs.py        # 从画面硬字幕识别歌词（OCR）
├── ocr_frames.swift      # burnin_subs.py 用的 macOS Vision 脚本
├── organize.py           # 把一堆音频整理成资料库
├── make_cover.py         # 给没有配图的音频生成文字封面
├── run_get_urls.sh       # 早期的单步脚本，留给喜欢
├── run_download.sh       #   一步一步跑的人；
├── run_transcribe.sh     #   设置在脚本顶部
└── local/                # 你自己的设置（*.conf），不进 git
```

各个 `run_*.sh` 单步脚本都同样会读取 `local/<脚本名>.conf`。

## 嵌入的元数据

| 标签 | 来源 |
|------|------|
| 标题 | 视频标题 |
| 作者、专辑 | 频道名称 |
| 年份 | 上传日期 |
| 封面 | 视频缩略图 |
| 歌词（`USLT`） | YouTube 字幕、Whisper 或 OCR；逐句同步 LRC |

## License

MIT
