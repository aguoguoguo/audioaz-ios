#!/usr/bin/env python3
"""Change the version of an unsigned IPA without rebuilding it. Works on Linux and macOS."""
import argparse
import plistlib
import zipfile

INFO = "Payload/AudioAZ.app/Info.plist"


def set_version(source: str, output: str, version: str, build: str) -> None:
    with zipfile.ZipFile(source) as old, zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as new:
        # A signature would no longer match a changed Info.plist.
        if any("_CodeSignature/" in name for name in old.namelist()):
            raise SystemExit(f"{source} is signed, so its version can't be changed.")
        plist = plistlib.loads(old.read(INFO))
        for key in ("CFBundleShortVersionString", "CFBundleVersion"):
            if key not in plist:
                raise SystemExit(f"{INFO} has no {key}.")
        plist["CFBundleShortVersionString"] = version
        plist["CFBundleVersion"] = build
        for item in old.infolist():
            data = old.read(item)  # Also checks the file isn't damaged.
            if item.filename == INFO:
                data = plistlib.dumps(plist, fmt=plistlib.FMT_BINARY)
            new.writestr(item, data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ipa", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--version", required=True, help="e.g. 1.0.28")
    parser.add_argument("--build", required=True, help="e.g. 28")
    args = parser.parse_args()
    set_version(args.ipa, args.output, args.version, args.build)
    print(f"Wrote {args.output} as {args.version} ({args.build})")
