"""Render a Markdown report to a print-quality PDF (Markdown -> HTML -> headless Chrome).

Usage: python scripts/build_report_pdf.py [reports/report.md] [reports/final_report.pdf] [--title "..."]
Relative image paths in the Markdown are resolved against the Markdown file's folder.
Requires: the `markdown` package and Google Chrome (macOS default path, or CHROME env var).
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import markdown

CSS = """
@page { size: A4; margin: 18mm 16mm 18mm 16mm; }
body { font-family: "Helvetica Neue", Arial, sans-serif; font-size: 10.5pt; line-height: 1.45; color: #1f2933; }
h1 { font-size: 22pt; color: #1f3a5f; margin: 0 0 6pt; }
h2 { font-size: 15pt; color: #1f3a5f; border-bottom: 1px solid #cbd2d9; padding-bottom: 3pt; margin-top: 18pt; page-break-after: avoid; }
h3 { font-size: 12pt; color: #243b53; margin-top: 12pt; page-break-after: avoid; }
p, li { orphans: 3; widows: 3; }
table { border-collapse: collapse; width: 100%; margin: 8pt 0; font-size: 9pt; page-break-inside: avoid; }
th { background: #1f3a5f; color: #fff; text-align: left; padding: 4pt 5pt; }
td { border-bottom: 1px solid #e4e7eb; padding: 3pt 5pt; vertical-align: top; }
tr:nth-child(even) td { background: #f5f7fa; }
img { max-width: 100%; display: block; margin: 8pt auto; page-break-inside: avoid; }
code { font-family: Menlo, Consolas, monospace; font-size: 8.5pt; background: #f0f4f8; padding: 0 2pt; }
pre { background: #f0f4f8; padding: 6pt; font-size: 8pt; white-space: pre-wrap; page-break-inside: avoid; }
blockquote { border-left: 3px solid #2a9d8f; margin: 8pt 0; padding: 2pt 10pt; color: #334e68; background: #f0fbf9; }
.toc ul { list-style: none; padding-left: 12pt; }
hr { border: none; border-top: 1px solid #cbd2d9; margin: 14pt 0; }
.newpage { page-break-before: always; }
.caption { font-size: 8.5pt; color: #52606d; margin-top: -4pt; }
.titleblock { margin-top: 40mm; }
.titleblock p { font-size: 12pt; color: #334e68; }
"""

CHROME_DEFAULT = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"


def main() -> None:
    ap = argparse.ArgumentParser()
    root = Path(__file__).resolve().parents[1]
    ap.add_argument("source", nargs="?", default=str(root / "reports" / "report.md"))
    ap.add_argument("target", nargs="?", default=str(root / "reports" / "final_report.pdf"))
    ap.add_argument("--title", default="Customer Retention and Revenue Concentration at a UK Online Retailer")
    args = ap.parse_args()

    src = Path(args.source).resolve()
    out = Path(args.target).resolve()
    chrome = os.environ.get("CHROME", CHROME_DEFAULT)
    if not Path(chrome).exists():
        sys.exit(f"Chrome not found at {chrome}; set the CHROME environment variable.")

    body = markdown.markdown(
        src.read_text(encoding="utf-8"),
        extensions=["tables", "fenced_code", "toc", "sane_lists", "attr_list"],
        extension_configs={"toc": {"toc_depth": "2-2"}},   # [TOC] lists chapters only
    )
    title = args.title or src.stem
    html = (f"<!doctype html><html><head><meta charset='utf-8'><title>{title}</title>"
            f"<base href='{src.parent.as_uri()}/'><style>{CSS}</style></head><body>{body}</body></html>")

    with tempfile.TemporaryDirectory() as tmp:
        page = Path(tmp) / "report.html"
        page.write_text(html, encoding="utf-8")
        profile = Path(tmp) / "chrome-profile"
        cmd = [chrome, "--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check",
               f"--user-data-dir={profile}", "--allow-file-access-from-files",
               "--no-pdf-header-footer", f"--print-to-pdf={out}", page.as_uri()]
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
        if result.returncode != 0 or not out.exists():
            sys.exit(f"Chrome failed ({result.returncode}): {result.stderr[-800:]}")
        shutil.rmtree(profile, ignore_errors=True)
    print(f"Wrote {out.name} ({out.stat().st_size / 1024:.0f} KB)")


if __name__ == "__main__":
    main()
