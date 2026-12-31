#!/usr/bin/env python3
"""Generate a SideStore source from the live 34306/jinsb GitHub releases."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from datetime import datetime
from pathlib import Path
from urllib.request import Request, urlopen

REPOSITORY = "34306/jinsb"
DEFAULT_SOURCE_URL = "https://raw.githubusercontent.com/NightVibes33/SideStore/main/sources/jinsb.json"
DEFAULT_BUNDLE_ID = "com.34306.jinsb"
ICON_URL = "https://raw.githubusercontent.com/34306/jinsb/main/jinsb/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
NEWS_IMAGE_URL = "https://raw.githubusercontent.com/34306/jinsb/main/docs/duo_home.jpg"


def fetch_releases() -> list[dict]:
    url = f"https://api.github.com/repos/{REPOSITORY}/releases?per_page=100"
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "jinsb-sidestore-source-generator",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token.strip()}"
    request = Request(url, headers=headers)
    with urlopen(request, timeout=30) as response:
        return json.load(response)


def clean_markdown(value: str) -> str:
    fence = chr(96) * 3
    value = re.sub(re.escape(fence) + r"[\s\S]*?" + re.escape(fence), "", value or "")
    value = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", value)
    value = value.replace("**", "").replace(chr(96), "")
    lines = []
    for line in value.splitlines():
        line = re.sub(r"^\s*#+\s*", "", line)
        line = re.sub(r"^\s*[-*+]\s+", "• ", line)
        line = line.strip()
        if line:
            lines.append(line)
    return "\n".join(lines).strip()


def release_caption(body: str) -> str:
    lines = [line.removeprefix("• ").strip() for line in clean_markdown(body).splitlines()]
    lines = [line for line in lines if line]
    preferred = next(
        (
            line
            for line in lines
            if re.match(
                r"^(Fix|Fixed|Adds|Added|Improves|Improved|Atria:|MilkyWay:|Settings:|2nd:|NetHUD:|Sources tab|Tweaks included)",
                line,
                re.IGNORECASE,
            )
            and not line.lower().startswith("superseded")
        ),
        None,
    )
    value = preferred or next(
        (
            line
            for line in lines
            if not re.match(
                r"^(iOS\s|Tested\b|Does not work in LiveContainer|Superseded\b|jinsb\.ipa)",
                line,
                re.IGNORECASE,
            )
        ),
        None,
    ) or (lines[0] if lines else "Release notes are available on GitHub.")
    if len(value) > 180:
        value = re.sub(r"\s+\S*$", "", value[:177]) + "…"
    return value


def choose_ipa_asset(release: dict) -> dict | None:
    assets = [asset for asset in release.get("assets", []) if asset.get("name", "").lower().endswith(".ipa")]
    if not assets:
        return None
    return next((asset for asset in assets if asset.get("name", "").lower() == "jinsb.ipa"), assets[0])


def iso_sort_key(release: dict) -> datetime:
    return datetime.fromisoformat(release["published_at"].replace("Z", "+00:00"))


def build_source(releases: list[dict], source_url: str, bundle_id: str) -> dict:
    published = []
    for release in releases:
        if release.get("draft") or not release.get("published_at"):
            continue
        asset = choose_ipa_asset(release)
        if asset is None:
            continue
        version = str(release.get("tag_name", "")).removeprefix("v")
        if not version:
            continue
        published.append((release, asset, version, clean_markdown(release.get("body", ""))))

    published.sort(key=lambda item: iso_sort_key(item[0]), reverse=True)
    if not published:
        raise RuntimeError("No published release with an IPA asset was found.")

    latest, latest_asset, latest_version, latest_description = published[0]
    versions = [
        {
            "version": version,
            "buildVersion": "1",
            "date": release["published_at"],
            "localizedDescription": description,
            "downloadURL": asset["browser_download_url"],
            "size": asset["size"],
            "minOSVersion": "26.5",
            "maxOSVersion": "27.2.1",
        }
        for release, asset, version, description in published
    ]

    app = {
        "name": "jinsb",
        "bundleIdentifier": bundle_id,
        "developerName": "34306",
        "subtitle": "SpringBoard tweaks and injection tools for iOS 27",
        "localizedDescription": (
            "A collection of SpringBoard tweaks and tools, including NetHUD, 2nd, "
            "MilkyWay, Atria, Dock5, DuoMirror, and Cylinder. Install the IPA "
            "directly; LiveContainer is not supported."
        ),
        "iconURL": ICON_URL,
        "tintColor": "#6B46C1",
        "category": "utilities",
        "beta": False,
        # Keep legacy fields because SideStore still requires a top-level downloadURL.
        "version": latest_version,
        "versionDate": latest["published_at"],
        "versionDescription": latest_description,
        "downloadURL": latest_asset["browser_download_url"],
        "size": latest_asset["size"],
        "versions": versions,
    }

    news = []
    for index, (release, _asset, version, _description) in enumerate(published):
        news.append(
            {
                "title": f"jinsb {version}",
                "identifier": f"jinsb-release-{re.sub(r'[^A-Za-z0-9._-]', '-', version)}",
                "caption": release_caption(release.get("body", "")),
                "date": release["published_at"],
                "tintColor": "#6B46C1",
                "imageURL": NEWS_IMAGE_URL,
                "notify": index == 0,
                "url": release["html_url"],
                "appID": bundle_id,
            }
        )

    return {
        "name": "jinsb",
        "identifier": bundle_id,
        "sourceURL": source_url,
        "subtitle": "SpringBoard tweaks and tools for iOS 27",
        "description": (
            "jinsb bundles SpringBoard tweaks and tools for iOS 27. Install the IPA "
            "directly with a signing tool that preserves arm64e. LiveContainer is not supported."
        ),
        "iconURL": ICON_URL,
        "website": "https://github.com/34306/jinsb",
        "tintColor": "#6B46C1",
        "featuredApps": [bundle_id],
        "apps": [app],
        "news": news,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default="sidestore.json", type=Path)
    parser.add_argument("--source-url", default=DEFAULT_SOURCE_URL)
    parser.add_argument("--bundle-id", default=DEFAULT_BUNDLE_ID)
    args = parser.parse_args()

    source = build_source(fetch_releases(), args.source_url, args.bundle_id)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"{args.output}: {len(source['apps'][0]['versions'])} versions, {len(source['news'])} news items")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"generate_jinsb_sidestore_source: {error}", file=sys.stderr)
        raise SystemExit(1)

