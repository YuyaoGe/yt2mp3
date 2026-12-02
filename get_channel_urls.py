#!/usr/bin/env python3
"""Extract every video URL from a YouTube channel or playlist into a text file.

- A channel root (https://www.youtube.com/@name) covers its Videos, Live and
  Shorts tabs; pick tabs with --tabs.
- A playlist URL, or a watch URL carrying &list=..., extracts that playlist.
- The same video listed twice (common in playlists) is written once.
- URLs already present in --skip files (e.g. earlier lists) are left out.
"""

import argparse
import os
import re
import sys

os.environ["PATH"] = "/opt/homebrew/bin:" + os.environ.get("PATH", "")

import yt_dlp

TABS = ("videos", "streams", "shorts")


def normalise(url):
    """watch?v=..&list=.. -> playlist?list=..; bare channel -> channel root."""
    m = re.search(r"[?&]list=([\w-]+)", url)
    if m:
        return f"https://www.youtube.com/playlist?list={m.group(1)}", "playlist"
    m = re.match(r"(https?://(?:www\.)?youtube\.com/(?:@[^/?#]+|channel/[\w-]+|c/[^/?#]+|user/[^/?#]+))"
                 r"(?:/(videos|streams|shorts|featured))?/?$", url)
    if m:
        return m.group(1), "channel" if m.group(2) in (None, "featured") else m.group(2)
    return url, "other"


def flat_ids(ydl, url):
    """All video ids under url, following nested tab/playlist entries."""
    info = ydl.extract_info(url, download=False)
    if not info:
        return [], {}
    out = []
    stack = list(info.get("entries") or [])
    while stack:
        e = stack.pop(0)
        if not e:
            continue
        if e.get("entries"):
            stack[:0] = list(e["entries"])
        elif e.get("_type") == "url" and e.get("ie_key") == "YoutubeTab":
            out += flat_ids(ydl, e["url"])[0]
        elif e.get("id"):
            out.append(e["id"])
    return out, info


def get_videos(source, cookies_file=None, browser=None, proxy=None, max_count=0, tabs=TABS):
    opts = {
        "extract_flat": True,
        "quiet": True,
        "no_warnings": True,
        "ignoreerrors": True,          # a channel without a Live tab is not an error
        "remote_components": ["ejs:github"],
        # cookies from a second account trip a needless check that empties the tab
        "extractor_args": {"youtubetab": {"skip": ["authcheck"]}},
    }
    if browser:
        opts["cookiesfrombrowser"] = (browser,)
    elif cookies_file:
        opts["cookiefile"] = cookies_file
    if proxy:
        opts["proxy"] = proxy

    url, kind = normalise(source)
    targets = [f"{url}/{t}" for t in tabs] if kind == "channel" else \
              [f"{url}/{kind}"] if kind in TABS else [url]

    ids, title = [], None
    with yt_dlp.YoutubeDL(opts) as ydl:
        for t in targets:
            found, info = flat_ids(ydl, t)
            title = title or info.get("channel") or info.get("uploader") or info.get("title")
            print(f"  {t.rsplit('/', 1)[-1] if kind == 'channel' else kind}: {len(found)}")
            ids += found
    unique = list(dict.fromkeys(ids))
    if len(unique) < len(ids):
        print(f"  dropped {len(ids) - len(unique)} duplicate(s)")
    if max_count > 0:
        unique = unique[:max_count]
    return [f"https://www.youtube.com/watch?v={i}" for i in unique], title


def read_ids(path):
    with open(path, encoding="utf-8") as fh:
        return set(re.findall(r"(?:v=|youtu\.be/)([\w-]{11})", fh.read()))


def main():
    p = argparse.ArgumentParser(
        description="Extract all video URLs from a YouTube channel or playlist",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""\
examples:
  %(prog)s https://www.youtube.com/@ChannelName -b chrome
  %(prog)s https://www.youtube.com/@ChannelName --tabs videos -n 50 -o urls.txt
  %(prog)s "https://www.youtube.com/watch?v=xxxx&list=PLxxxx" -b edge
  %(prog)s https://www.youtube.com/@ChannelName --skip input_old.txt
""")
    p.add_argument("source", help="channel (@name, /channel/UC...) or playlist / watch?...&list= URL")
    p.add_argument("-o", "--output", default="channel_urls.txt", help="output file (default: channel_urls.txt)")
    p.add_argument("-c", "--cookies", default="cookies.txt", help="Netscape cookies file (default: cookies.txt)")
    p.add_argument("-b", "--browser", default=None,
                   choices=["safari", "chrome", "firefox", "edge", "brave", "opera", "chromium"],
                   help="read cookies straight from this browser; overrides --cookies")
    p.add_argument("-n", "--max-count", type=int, default=0, help="keep at most N videos (default: 0 = all)")
    p.add_argument("--tabs", default=",".join(TABS),
                   help="channel tabs to include (default: videos,streams,shorts)")
    p.add_argument("--skip", action="append", default=[], metavar="FILE",
                   help="leave out videos already listed in FILE (repeatable)")
    p.add_argument("--proxy", default=None, help="proxy URL (e.g. socks5://127.0.0.1:1080)")
    args = p.parse_args()

    cookies = None
    if not args.browser:
        if os.path.isfile(args.cookies):
            cookies = args.cookies
        else:
            print(f"Note: no cookies ({args.cookies} not found); continuing without login")

    tabs = tuple(t.strip() for t in args.tabs.split(",") if t.strip() in TABS) or TABS
    print(f"Extracting from: {args.source}")
    urls, title = get_videos(args.source, cookies, args.browser, args.proxy, args.max_count, tabs)

    if args.skip:
        seen = set().union(*(read_ids(f) for f in args.skip if os.path.isfile(f)))
        before = len(urls)
        urls = [u for u in urls if u[-11:] not in seen]
        print(f"  skipped {before - len(urls)} already listed")

    if not urls:
        print("No videos found.")
        sys.exit(1)
    with open(args.output, "w", encoding="utf-8") as fh:
        fh.writelines(u + "\n" for u in urls)
    print(f"Found {len(urls)} video(s){f' from {title}' if title else ''}. Written to {args.output}")


if __name__ == "__main__":
    main()
