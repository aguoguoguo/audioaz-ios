#!/usr/bin/env python3
"""Generate an AltStore / Flarestore compatible source.json for AudioAZ."""
import argparse
import datetime
import json
import os


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", required=True, help="GitHub owner/repo, e.g. aguoguoguo/audioaz-ios")
    parser.add_argument("--version", required=True, help="Marketing version, e.g. 1.0.0")
    parser.add_argument("--build", required=True, help="Build number, e.g. 1")
    parser.add_argument("--ipa", required=True, help="Path to built AudioAZ.ipa")
    parser.add_argument("--tag", required=True, help="GitHub release tag, e.g. v1.0.0-1")
    parser.add_argument("--output", required=True, help="Output path for source.json")
    parser.add_argument("--notes", default="Ad-free native iOS audiobook player for AudioAZ.", help="Release notes")
    args = parser.parse_args()

    size = os.path.getsize(args.ipa)
    now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    download_url = f"https://github.com/{args.repo}/releases/download/{args.tag}/AudioAZ.ipa"
    icon_url = f"https://raw.githubusercontent.com/{args.repo}/main/docs/icon.png"

    existing_versions = []
    if os.path.exists(args.output):
        try:
            with open(args.output, "r", encoding="utf-8") as f:
                old = json.load(f)
                existing_versions = old.get("apps", [{}])[0].get("versions", [])
        except Exception:
            existing_versions = []

    new_entry = {
        "version": args.version,
        "buildVersion": str(args.build),
        "date": now_iso,
        "localizedDescription": args.notes,
        "downloadURL": download_url,
        "size": size,
        "minOSVersion": "17.0",
    }

    # Prepend new version and deduplicate by (version, buildVersion)
    versions = [new_entry] + [
        v for v in existing_versions
        if not (v.get("version") == args.version and str(v.get("buildVersion")) == str(args.build))
    ][:10]

    source = {
        "name": "AudioAZ (Ad-Free)",
        "identifier": "com.aguoguoguo.audioaz.source",
        "subtitle": "Ad-free native iOS audiobook app for AudioAZ",
        "description": "Stream and download thousands of free public-domain audiobooks from AudioAZ with read-along ebooks, sleep timer, kids mode, and zero ads.",
        "iconURL": icon_url,
        "website": f"https://github.com/{args.repo}",
        "tintColor": "#C4633E",
        "apps": [
            {
                "name": "AudioAZ",
                "bundleIdentifier": "com.aguoguoguo.AudioAZ",
                "developerName": "Austin Guo",
                "subtitle": "Ad-free audiobooks & read-along ebooks",
                "localizedDescription": (
                    "Ad-free native iOS client for AudioAZ.\n\n"
                    "- Stream thousands of free audiobooks with zero ads and no account required\n"
                    "- Unlimited offline downloads (audio + read-along ebook chapters)\n"
                    "- Synced Read-Along ebook reader with Paper, Sepia, and Dark themes\n"
                    "- Background playback, Lock Screen & CarPlay-compatible Now Playing controls\n"
                    "- Playback speed (0.75x-2.0x), Sleep Timer (incl. End of Chapter), and timestamped Bookmarks\n"
                    "- Kids Mode, CEFR English learner levels (A1-C2), Curated Collections, and multi-language catalog"
                ),
                "iconURL": icon_url,
                "tintColor": "#C4633E",
                "category": "books",
                "versions": versions,
                "appPermissions": {
                    "entitlements": [],
                    "privacy": {}
                }
            }
        ],
        "news": []
    }

    os.makedirs(os.path.dirname(args.output) or ".", exist_ok=True)
    with open(args.output, "w", encoding="utf-8") as f:
        json.dump(source, f, indent=2)
        f.write("\n")
    print(f"Wrote {args.output} ({size} bytes IPA)")


if __name__ == "__main__":
    main()
