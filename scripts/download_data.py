"""Download the Online Retail II source file from the UCI Machine Learning Repository.

Saves https://archive.ics.uci.edu/static/public/502/online+retail+ii.zip to
data/raw/online_retail_ii.zip and verifies its SHA-256 checksum, so the analysis always runs on
the exact file it was built with (UCI shows no data revision since publication; see
docs/data_provenance.md). The download is about 44 MB and the UCI server can be slow.

Usage: python scripts/download_data.py [--force]
"""
from __future__ import annotations

import argparse
import hashlib
import shutil
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
import config  # noqa: E402


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main(force: bool) -> None:
    target = config.RAW_ZIP
    if target.exists() and not force:
        status = "OK" if sha256_of(target) == config.RAW_ZIP_SHA256 else "CHECKSUM MISMATCH"
        print(f"{target.relative_to(ROOT)} already present ({status}); use --force to download again")
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    partial = target.with_suffix(".part")
    print(f"Downloading {config.SOURCE_URL}")
    request = urllib.request.Request(config.SOURCE_URL, headers={"User-Agent": "python-urllib"})
    with urllib.request.urlopen(request, timeout=600) as response, partial.open("wb") as out:
        shutil.copyfileobj(response, out)
    actual = sha256_of(partial)
    if actual != config.RAW_ZIP_SHA256:
        partial.unlink()
        sys.exit(f"Checksum mismatch: expected {config.RAW_ZIP_SHA256}, got {actual}. File not saved.")
    partial.replace(target)
    print(f"Saved {target.relative_to(ROOT)} ({target.stat().st_size:,} bytes, SHA-256 verified)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--force", action="store_true", help="download even if the file exists")
    main(parser.parse_args().force)
