"""Read-only identity and version checks for a pair of signed APKs or .app bundles."""

import argparse
import plistlib
import re
import subprocess
from pathlib import Path


def output(*args):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE).stdout


def version(value):
    parts = str(value).split(".")
    if not 1 <= len(parts) <= 3 or not all(p.isdecimal() for p in parts):
        raise ValueError("Expected one to three numeric version components")
    return tuple(map(int, parts)) + (0,) * (3 - len(parts))


def android(path):
    report = output("apksigner", "verify", "--print-certs", path).decode()
    certs = sorted(re.findall(
        r"^(?:V[\d.]+ )?Signer(?: #\d+)?:? certificate SHA-256 digest: ([0-9a-fA-F]{64})$", report, re.M
    ))
    manifest = output("aapt", "dump", "badging", path).decode()
    fields = dict(re.findall(r"(\w+)='([^']*)'", manifest.splitlines()[0]))
    if not certs or not fields.get("name"):
        raise ValueError("Missing signer or package name")
    return fields["name"], certs, (int(fields["versionCode"]),)


def ios(path):
    output("codesign", "--verify", "--deep", "--strict", path)
    info = plistlib.loads((path / "Info.plist").read_bytes())
    entitlements = plistlib.loads(output("codesign", "-d", "--entitlements", ":-", path))
    identity = entitlements["application-identifier"]
    if not identity.endswith("." + info["CFBundleIdentifier"]):
        raise ValueError("Application identifier does not match Info.plist")
    return info["CFBundleIdentifier"], identity, (
        version(info["CFBundleShortVersionString"]), version(info["CFBundleVersion"])
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("installed", type=Path)
    parser.add_argument("candidate", type=Path)
    args = parser.parse_args()
    inspect = {".apk": android, ".app": ios}.get(args.installed.suffix)
    if inspect is None or args.installed.suffix != args.candidate.suffix:
        parser.error("Use two .apk files or two .app directories")
    try:
        old, new = inspect(args.installed), inspect(args.candidate)
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError,
            plistlib.InvalidFileException) as error:
        parser.error(f"Could not verify artifact: {error}")
    problems = []
    if old[0] != new[0]:
        problems.append("different package identifiers")
    if old[1] != new[1]:
        problems.append("different signing identities")
    if new[2] <= old[2]:
        problems.append("version does not advance")
    if problems:
        parser.error(", ".join(problems))
    print(f"{old[0]} passed identity and version checks. Device upgrade still required.")


if __name__ == "__main__":
    main()
