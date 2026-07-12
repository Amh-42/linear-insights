#!/usr/bin/env python3
"""
md2pdf.py — turn ANY Markdown file into a clean A4 PDF.

One-liner:
    python3 md2pdf.py path/to/DOC.md

Output is written next to the input (DOC.pdf). The cover title is taken from the
first `# ` heading; an italic line right under it becomes the subtitle. A few
`Key: value` lines near the top (Author, Status, Category, Last edited, ...) are
lifted into the cover meta. Everything else is rendered as the body, with
orphan-safe heading grouping (a heading never sits alone at the foot of a page).

The intermediate HTML is written to a temporary file and deleted once the PDF
is ready. Rendering uses headless Chrome/Chromium — no external Python libs.

Optional overrides:
    python3 md2pdf.py DOC.md --title "T" --sub "S" --brand "My Team"
    python3 md2pdf.py DOC.md --out OTHER.pdf

The cover brand line defaults to $LIN_PDF_BRAND, then "Linear Insights".
Set $CHROME_PATH to point at a specific Chrome/Chromium binary.
"""

from __future__ import annotations

import argparse
import html as html_lib
import os
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path

TODAY = datetime.today().strftime("%Y-%m-%d")

# Key: value lines near the top we are willing to surface in the cover meta.
META_KEYS = ("author", "status", "category", "last edited", "reviewers",
             "version", "date", "owners", "scope")

# How many lines of content a heading needs beneath it on the same page before
# a page break is allowed. If fewer fit, the heading moves to the next page.
MIN_LINES_AFTER = 5
# Don't drag a block taller than this into the keep-together group (a long table
# or code block would otherwise be forced whole onto the next page).
TALL_BLOCK_LINES = 14
# Rough characters per rendered line, for estimating paragraph height.
CHARS_PER_LINE = 92

CHROME_CANDIDATES = (
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Chromium.app/Contents/MacOS/Chromium",
    "/usr/bin/google-chrome",
    "/usr/bin/google-chrome-stable",
    "/usr/bin/chromium",
    "/usr/bin/chromium-browser",
    "/snap/bin/chromium",
)


def find_chrome() -> str:
    env = os.environ.get("CHROME_PATH")
    if env and Path(env).exists():
        return env
    for path in CHROME_CANDIDATES:
        if Path(path).exists():
            return path
    for name in ("google-chrome", "google-chrome-stable", "chromium", "chromium-browser"):
        found = shutil.which(name)
        if found:
            return found
    raise SystemExit(
        "Chrome/Chromium not found. Install Google Chrome, or set CHROME_PATH "
        "to the browser binary (e.g. export CHROME_PATH=/usr/bin/chromium)."
    )


# ---------------------------------------------------------------------------
# Minimal Markdown -> HTML (no external libs)
# ---------------------------------------------------------------------------

def esc(s: str) -> str:
    return html_lib.escape(s, quote=False)


_INLINE_CODE = re.compile(r"`([^`]+?)`")
_BOLD = re.compile(r"\*\*([^*]+?)\*\*")
_ITAL = re.compile(r"(?<![*_\w])\*([^*\n]+?)\*(?!\*)")
_LINK = re.compile(r"\[([^\]]+)\]\(([^)]+)\)")
_WIKI = re.compile(r"\[\[([^\]]+?)\]\]")


def inline(text: str) -> str:
    """Inline markdown -> html. Order matters."""
    # Stash code spans so other rules can't touch them.
    spans: list[str] = []

    def stash(m: re.Match) -> str:
        spans.append(esc(m.group(1)))
        return f"\x00{len(spans) - 1}\x00"

    text = _INLINE_CODE.sub(stash, text)
    text = esc(text)

    text = _BOLD.sub(r"<strong>\1</strong>", text)
    text = _ITAL.sub(r"<em>\1</em>", text)
    text = _LINK.sub(r'<a href="\2">\1</a>', text)
    text = _WIKI.sub(r"<span class='wiki'>\1</span>", text)

    def restore(m: re.Match) -> str:
        return f"<code>{spans[int(m.group(1))]}</code>"

    return re.sub(r"\x00(\d+)\x00", restore, text)


def parse_table(lines: list[str], start: int) -> tuple[str, int]:
    """Parse a GFM table starting at `start` (header line). Returns (html, next_index)."""
    def split_row(row: str) -> list[str]:
        row = row.strip()
        if row.startswith("|"):
            row = row[1:]
        if row.endswith("|"):
            row = row[:-1]
        return [c.strip() for c in re.split(r"(?<!\\)\|", row)]

    header = split_row(lines[start])
    sep = split_row(lines[start + 1])
    aligns: list[str] = []
    for s in sep:
        left = s.startswith(":")
        right = s.endswith(":")
        aligns.append("center" if left and right else "right" if right else "left")

    i = start + 2
    rows: list[list[str]] = []
    while i < len(lines) and lines[i].strip().startswith("|"):
        rows.append(split_row(lines[i]))
        i += 1

    out = ["<table>", "<thead><tr>"]
    for col, a in zip(header, aligns):
        out.append(f"<th style='text-align:{a}'>{inline(col)}</th>")
    out.append("</tr></thead><tbody>")
    for r in rows:
        out.append("<tr>")
        for idx, cell in enumerate(r):
            a = aligns[idx] if idx < len(aligns) else "left"
            out.append(f"<td style='text-align:{a}'>{inline(cell)}</td>")
        out.append("</tr>")
    out.append("</tbody></table>")
    return "\n".join(out), i


def parse_list(lines: list[str], start: int, ordered: bool) -> tuple[str, int]:
    tag = "ol" if ordered else "ul"
    pat = re.compile(r"^\d+\.\s+(.*)$") if ordered else re.compile(r"^[-*+]\s+(.*)$")
    items: list[str] = []
    i = start
    while i < len(lines):
        line = lines[i]
        if not line.strip():
            # Allow a single blank between items.
            if i + 1 < len(lines) and pat.match(lines[i + 1]):
                i += 1
                continue
            break
        m = pat.match(line)
        if m:
            content = m.group(1)
            # Task list `[ ]` / `[x]`
            tm = re.match(r"^\[( |x|X)\]\s+(.*)$", content)
            if tm:
                checked = tm.group(1).lower() == "x"
                box = "&#9745;" if checked else "&#9744;"
                items.append(f"<li class='task'>{box} {inline(tm.group(2))}</li>")
            else:
                items.append(f"<li>{inline(content)}</li>")
            i += 1
            continue
        # Continuation line (indented or wrapped): append to last item.
        if items and (line.startswith("  ") or line.startswith("\t")):
            items[-1] = items[-1].replace("</li>", f" {inline(line.strip())}</li>")
            i += 1
            continue
        break
    return f"<{tag}>{''.join(items)}</{tag}>", i


def render_blocks(md: str) -> list[str]:
    """Block-level MD -> list of top-level HTML blocks (so headings can be grouped)."""
    lines = md.splitlines()
    i, n = 0, len(lines)
    out: list[str] = []

    def flush_para(buf: list[str]) -> None:
        if not buf:
            return
        text = " ".join(line.strip() for line in buf).strip()
        if text:
            out.append(f"<p>{inline(text)}</p>")

    para: list[str] = []
    while i < n:
        line = lines[i]
        stripped = line.strip()

        if not stripped:
            flush_para(para); para = []; i += 1; continue

        if stripped in ("---", "***", "* * *"):
            flush_para(para); para = []; out.append("<hr/>"); i += 1; continue

        if stripped.startswith("```"):
            flush_para(para); para = []
            i += 1
            code: list[str] = []
            while i < n and not lines[i].strip().startswith("```"):
                code.append(lines[i]); i += 1
            i += 1
            out.append(f"<pre><code>{esc(chr(10).join(code))}</code></pre>")
            continue

        m = re.match(r"^(#{1,6})\s+(.*?)\s*#*$", line)
        if m:
            flush_para(para); para = []
            level = len(m.group(1))
            out.append(f"<h{level}>{inline(m.group(2))}</h{level}>")
            i += 1; continue

        if stripped.startswith("> "):
            flush_para(para); para = []
            quote: list[str] = []
            while i < n and lines[i].strip().startswith("> "):
                quote.append(lines[i].strip()[2:]); i += 1
            out.append(f"<blockquote><p>{inline(' '.join(quote))}</p></blockquote>")
            continue

        if "|" in line and i + 1 < n and re.match(
            r"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)+\|?\s*$", lines[i + 1]
        ):
            flush_para(para); para = []
            html_block, i = parse_table(lines, i)
            out.append(html_block)
            continue

        if re.match(r"^[-*+]\s+", line):
            flush_para(para); para = []
            html_block, i = parse_list(lines, i, ordered=False)
            out.append(html_block); continue

        if re.match(r"^\d+\.\s+", line):
            flush_para(para); para = []
            html_block, i = parse_list(lines, i, ordered=True)
            out.append(html_block); continue

        para.append(line); i += 1

    flush_para(para)
    return out


# ---------------------------------------------------------------- heading grouping

def is_heading(block: str) -> bool:
    return bool(re.match(r"^<h[1-6][\s>]", block))


def strip_tags(block: str) -> str:
    return re.sub(r"<[^>]+>", "", block)


def estimate_lines(block: str) -> int:
    """Rough rendered-line count for a top-level HTML block."""
    if block.startswith("<table"):
        return 3 + len(re.findall(r"<tr", block))
    if block.startswith("<pre"):
        return 2 + block.count("\n")
    if block.startswith(("<ul", "<ol")):
        return max(block.count("<li"), 1)
    if block.startswith("<hr"):
        return 1
    text = strip_tags(block).strip()
    return max(1, -(-len(text) // CHARS_PER_LINE))


def group_headings(blocks: list[str]) -> str:
    """Wrap each heading together with the following blocks (up to ~MIN_LINES_AFTER
    lines) in a `break-inside: avoid` div, so a heading never orphans at a page foot."""
    out: list[str] = []
    i, n = 0, len(blocks)
    while i < n:
        block = blocks[i]
        if not is_heading(block):
            out.append(block)
            i += 1
            continue

        group = [block]
        lines = 0
        j = i + 1
        while j < n and lines < MIN_LINES_AFTER:
            nxt = blocks[j]
            if is_heading(nxt):
                break
            nxt_lines = estimate_lines(nxt)
            # A tall block won't fit in a keep-together group; only pull it in if
            # the heading still has no content under it (so it isn't left alone).
            if nxt_lines > TALL_BLOCK_LINES and lines > 0:
                break
            group.append(nxt)
            lines += nxt_lines
            j += 1
            if nxt_lines > TALL_BLOCK_LINES:
                break
        out.append('<div class="heading-group">\n' + "\n".join(group) + "\n</div>")
        i = j
    return "\n".join(out)


# ---------------------------------------------------------------- template

CSS = r"""
@page { size: A4; margin: 20mm 20mm 20mm 20mm; }
:root { --ink:#16181D; --mute:#5C636E; --faint:#9AA0AB; --rule:#E2E5EA; --row:#F6F7F9;
        --accent:#34507E; --dark:#2E3440; --code:#F4F5F7; }
* { box-sizing: border-box; }
html, body { font-family:-apple-system,"Inter","Helvetica Neue",Arial,sans-serif; color:var(--ink);
             font-size:11.3pt; line-height:1.62; margin:0; -webkit-font-smoothing:antialiased; }

/* cover — fixed box, absolutely-placed pieces (no flexbox fragmentation) */
.cover { position:relative; height:250mm; page-break-after:always; }
.cover .top { position:absolute; top:0; left:0; display:flex; align-items:center; gap:9pt; font-size:9.5pt; letter-spacing:0.2em; text-transform:uppercase; color:var(--mute); font-weight:700; }
.cover .top .dot { width:10pt; height:10pt; border-radius:2pt; background:var(--accent); }
.cover .center { position:absolute; top:90mm; left:0; right:0; }
.cover h1 { font-size:38pt; line-height:1.06; letter-spacing:-0.02em; margin:0 0 6mm; border:0; padding:0; }
.cover .sub { font-size:14pt; color:var(--mute); max-width:155mm; line-height:1.4; }
.cover .meta { position:absolute; bottom:0; left:0; right:0; border-top:1px solid var(--ink); padding-top:6mm; display:grid; grid-template-columns:1fr 1fr 1fr; gap:5mm 12mm; font-size:9.5pt; color:var(--ink); }
.cover .meta b { display:block; font-size:8pt; letter-spacing:0.12em; text-transform:uppercase; color:var(--faint); margin-bottom:2pt; }

/* body */
.heading-group { break-inside: avoid; }
h1, h2, h3 { break-after: avoid; }
h1 { font-size:21pt; letter-spacing:-0.01em; margin:0 0 10pt; padding-bottom:5pt; border-bottom:2px solid var(--ink); page-break-before:always; }
.body > .heading-group:first-of-type h1 { page-break-before: avoid; }
h2 { font-size:13.5pt; color:var(--accent); margin:17pt 0 5pt; }
h3 { font-size:11.3pt; margin:12pt 0 3pt; }
h4 { font-size:10.5pt; color:var(--mute); margin:10pt 0 3pt; }
p { margin:0 0 6pt; }
strong { font-weight:700; } em { font-style:italic; }
hr { border:0; border-top:1px solid var(--rule); margin:14pt 0; }
ul, ol { margin:0 0 7pt 17pt; } li { margin-bottom:2.5pt; }
li.task { list-style:none; margin-left:-12pt; line-height:1.7; }
a { color:var(--accent); text-decoration:none; }
code { background:var(--code); border:1px solid var(--rule); border-radius:3pt; padding:0.5pt 3pt; font-size:9pt; font-family:"SF Mono","Menlo",monospace; }
pre { background:var(--code); border:1px solid var(--rule); border-left:3px solid var(--accent); border-radius:5pt; padding:9pt 12pt; margin:8pt 0 11pt; overflow:hidden; white-space:pre-wrap; page-break-inside:avoid; }
pre code { background:none; border:0; padding:0; font-size:8.8pt; line-height:1.5; }
blockquote { margin:0 0 11pt; padding:7pt 13pt; border:1px solid var(--rule); border-left:3px solid var(--accent); background:var(--row); border-radius:0 5pt 5pt 0; }
blockquote p { margin:0; }

/* tables */
table { width:100%; border-collapse:collapse; margin:7pt 0 11pt; font-size:9.4pt; page-break-inside:avoid; }
thead th { text-align:left; background:var(--dark); color:#fff; padding:5pt 8pt; font-weight:600; font-size:9pt; }
thead th:first-child { border-radius:5pt 0 0 0; } thead th:last-child { border-radius:0 5pt 0 0; }
tbody td { padding:4.5pt 8pt; border-bottom:1px solid var(--rule); vertical-align:top; }
tbody tr:nth-child(even) td { background:var(--row); }
tbody tr:last-child td { border-bottom:1px solid var(--ink); }
"""


def parse_front(lines: list[str]) -> tuple[str, str, list[tuple[str, str]], list[str]]:
    """Pull title (first #), optional italic subtitle, and a few Key: value meta
    lines off the top. Returns (title, subtitle, meta, remaining_body_lines)."""
    title, subtitle = "", ""
    meta: list[tuple[str, str]] = []
    i = 0
    n = len(lines)

    # title = first level-1 heading
    while i < n and not lines[i].startswith("# "):
        i += 1
    if i < n:
        title = lines[i][2:].strip()
        i += 1

    body_start = i
    # scan a short window after the title for subtitle + meta lines
    scan_end = min(n, i + 14)
    consumed: set[int] = set()
    for j in range(i, scan_end):
        s = lines[j].strip()
        if not s:
            continue
        if s.startswith("#"):
            break
        # italic-only line -> subtitle (first one wins)
        m = re.fullmatch(r"[*_](.+)[*_]", s)
        if m and not subtitle:
            subtitle = m.group(1).strip()
            consumed.add(j)
            continue
        # Key: value meta line
        mk = re.match(r"^([A-Za-z][\w ]{1,18}):\s+(.+)$", s)
        if mk and mk.group(1).strip().lower() in META_KEYS:
            meta.append((mk.group(1).strip(), mk.group(2).strip()))
            consumed.add(j)
            continue
        # a normal paragraph line -> stop scanning front matter
        break

    remaining = [ln for k, ln in enumerate(lines) if k >= body_start and k not in consumed]
    return title, subtitle, meta[:3], remaining


def cover(title: str, subtitle: str, meta: list[tuple[str, str]], brand: str) -> str:
    if not meta:
        meta = [("Compiled", TODAY)]
    elif len(meta) < 3:
        meta = meta + [("Compiled", TODAY)]
    cells = "".join(f"<div><b>{esc(k)}</b>{esc(v)}</div>" for k, v in meta[:3])
    sub = f'<div class="sub">{esc(subtitle)}</div>' if subtitle else ""
    return f"""
    <section class="cover">
      <div class="top"><span class="dot"></span> {esc(brand)}</div>
      <div class="center">
        <h1>{esc(title)}</h1>
        {sub}
      </div>
      <div class="meta">{cells}</div>
    </section>
    """


def chrome_to_pdf(html_path: Path, pdf_path: Path) -> None:
    cmd = [find_chrome(), "--headless=old", "--disable-gpu", "--no-sandbox",
           "--hide-scrollbars", "--no-pdf-header-footer",
           f"--print-to-pdf={pdf_path}", f"file://{html_path}"]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stderr, file=sys.stderr)
        raise SystemExit("Chrome failed")


def main() -> None:
    ap = argparse.ArgumentParser(description="Markdown -> clean A4 PDF.")
    ap.add_argument("src", help="path to the .md file")
    ap.add_argument("--out", default=None, help="output .pdf path (default: alongside source)")
    ap.add_argument("--title", default=None)
    ap.add_argument("--sub", default=None)
    ap.add_argument("--brand", default=os.environ.get("LIN_PDF_BRAND", "Linear Insights"))
    args = ap.parse_args()

    src = Path(args.src).resolve()
    if not src.exists():
        raise SystemExit(f"missing source: {src}")
    out = Path(args.out).resolve() if args.out else src.with_suffix(".pdf")

    title, subtitle, meta, body_lines = parse_front(src.read_text().splitlines())
    if args.title:
        title = args.title
    if args.sub is not None:
        subtitle = args.sub
    if not title:
        title = src.stem.replace("_", " ")

    body = group_headings(render_blocks("\n".join(body_lines).lstrip("\n")))

    html = f"""<!DOCTYPE html><html lang="en"><head><meta charset="UTF-8">
<title>{esc(title)}</title><style>{CSS}</style></head>
<body>{cover(title, subtitle, meta, args.brand)}<section class="body">{body}</section></body></html>"""

    # The HTML is a temporary intermediate: write it, render the PDF, delete it.
    fd, tmp_name = tempfile.mkstemp(suffix=".html", prefix=src.stem + "-")
    tmp_html = Path(tmp_name)
    try:
        with os.fdopen(fd, "w") as f:
            f.write(html)
        chrome_to_pdf(tmp_html, out)
    finally:
        tmp_html.unlink(missing_ok=True)

    print(f"  -> {out}  ({out.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
