#!/usr/bin/env python3
"""After publishing a DMG, run python3 site/update_release_archive.py before the site build."""
import json
import re
import subprocess
from datetime import datetime, timedelta, timezone
from pathlib import Path

ARCHIVE = Path(__file__).with_name("releases_archive.json")


def snapshot(releases):
    rows = []
    for release in releases:
        tag = release["tag_name"]
        if release["draft"] or release["prerelease"] or not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
            continue
        installer = next((asset for asset in release["assets"]
                          if asset["name"] == "Flipic.dmg" and asset["state"] == "uploaded"), None)
        if installer is None:
            continue
        # Changelog dates use the release team's local day (UTC+8).
        published = datetime.fromisoformat(release["published_at"].replace("Z", "+00:00"))
        rows.append({
            "version": tag[1:],
            "tag": tag,
            "date": published.astimezone(timezone(timedelta(hours=8))).date().isoformat(),
            "size_bytes": installer["size"],
            "dmg_url": installer["browser_download_url"],
            "release_url": release["html_url"],
        })
    return sorted(rows, key=lambda row: tuple(map(int, row["version"].split("."))), reverse=True)


if __name__ == "__main__":
    pages = json.loads(subprocess.check_output(
        ["gh", "api", "--paginate", "--slurp", "repos/xmasdong/flipic/releases?per_page=100"]
    ))
    rows = snapshot(release for page in pages for release in page)
    current = json.loads((ARCHIVE.parent.parent / "docs/version.json").read_text())["version"]
    if not any(row["version"] == current for row in rows):
        raise SystemExit(f"Cannot find the published {current} DMG. Archive left unchanged.")
    ARCHIVE.write_text(json.dumps(rows, indent=2) + "\n")
    print(f"{ARCHIVE.name}: {len(rows)} installers")
