"""Publish a validated, immutable Packager ZIP. Never automatically retry a POST."""
import argparse
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path
from zipfile import ZipFile

from release_package import ROOT, VERSION, metadata, require

CF_BASE = "https://wow.curseforge.com"
WAGO_BASE = "https://addons.wago.io"
HEADING = re.compile(r"^##[ \t]+v?[ \t]*([0-9]+(?:\.[0-9]+)+)[ \t]*$", re.M)
MAX_NOTES = 2500

def version_notes(text, version):
    headings = list(HEADING.finditer(text))
    matches = [(i, h) for i, h in enumerate(headings) if h.group(1) == version]
    if not matches:
        return None
    require(len(matches) == 1, f"Duplicate release notes for {version}")
    i, heading = matches[0]
    end = headings[i + 1].start() if i + 1 < len(headings) else len(text)
    notes = text[heading.end():end].strip()
    require(bool(notes), f"Empty release notes for {version}")
    return notes

def build_notes(changelog, concise, version):
    notes = version_notes(concise, version) or version_notes(changelog, version)
    require(notes and len(notes) <= MAX_NOTES,
            f"Add concise notes for {version} to tests/release-notes.md (max {MAX_NOTES} characters)")
    return notes + "\n"

def retail_patches(interface):
    values = [part.strip() for part in interface.split(",")]
    require(all(re.fullmatch(r"[0-9]{6}", part) for part in values),
            "Expected six-digit Retail TOC interface numbers")
    return list(dict.fromkeys(f"{int(p[:2])}.{int(p[2:4])}.{int(p[4:])}" for p in values))

def curse_version_ids(data, patches):
    ids = []
    for patch in patches:
        matches = [v["id"] for v in data
                   if v.get("gameVersionTypeID") == 517 and v.get("name") == patch]
        require(len(matches) == 1 and isinstance(matches[0], int),
                f"CurseForge has no unambiguous exact Retail patch {patch}")
        ids.append(matches[0])
    return ids

def wago_patches(data, patches):
    known = data.get("patches", {}).get("retail", [])
    require(all(patch in known for patch in patches),
            "Wago does not know every declared Retail patch; refusing fallback")
    return patches

def token(name):
    value = os.environ.get(name, "")
    require(bool(value) and "\n" not in value and "\r" not in value,
            f"Missing or invalid {name}")
    return value

def request(url, headers=None, form=None):
    """No redirects, automatic retries, token printing, or response-body logging."""
    with tempfile.TemporaryDirectory() as directory:
        result = Path(directory) / "response"
        command = ["curl", "--silent", "--show-error", "--proto", "=https",
                   "--connect-timeout", "15", "--max-time", "180", "--retry", "0",
                   "--output", str(result), "--write-out", "%{http_code}"]
        for header in headers or []:
            command.extend(["--header", header])
        for value in form or []:
            command.extend(["--form", value])
        command.append(url)
        response = subprocess.run(command, capture_output=True, text=True, check=False)
        require(response.returncode == 0,
                "Network request failed; if uploading, verify the platform dashboard before any retry")
        require(response.stdout.isdigit(), "Unexpected HTTP status")
        return int(response.stdout), result.read_bytes()

def json_response(status, body, expected=200):
    require(status == expected, f"API request failed (HTTP {status})")
    try:
        return json.loads(body)
    except ValueError:
        raise SystemExit("Expected a JSON API response") from None

def guard(version, destination):
    repo = os.environ["GITHUB_REPOSITORY"]
    require(re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repo), "Invalid repository")
    status, body = request(f"https://api.github.com/repos/{repo}/releases/tags/{version}",
                           ["Authorization: Bearer " + token("GH_TOKEN"),
                            "Accept: application/vnd.github+json", "User-Agent: Accountant-release"])
    if destination in {"all", "github-only"}:
        require(status == 404, f"GitHub release lookup returned HTTP {status}; refusing creation or overwrite")
    else:
        release = json_response(status, body)
        require(release.get("tag_name") == version and not release.get("draft")
                and not release.get("prerelease"), "Recovery needs an existing stable GitHub release")
        assets = [a for a in release.get("assets", [])
                  if a.get("name") == f"Accountant-{version}.zip" and a.get("state") == "uploaded"]
        require(len(assets) == 1, "Recovery requires exactly one canonical release ZIP")
    print("PASS: GitHub release state is appropriate for selected destination")

def prepare(version, directory):
    changelog = (ROOT / "ChangeLog.md").read_text(encoding="utf-8-sig")
    toc = (ROOT / "Accountant.toc").read_text(encoding="utf-8-sig")
    actual_version, interface = metadata(toc, changelog, version)
    notes = build_notes(changelog, (ROOT / "tests/release-notes.md").read_text(encoding="utf-8-sig"), actual_version)
    zip_path = directory / f"Accountant-{version}.zip"
    with ZipFile(zip_path) as z:
        packaged = z.read("Accountant/Accountant.toc").decode("utf-8-sig")
    for field, expected in [("X-Curse-Project-ID", "17648"), ("X-Wago-ID", "RBKpWq6E")]:
        pattern = "^## " + re.escape(field) + r":[ \t]*" + re.escape(expected) + r"[ \t]*\r?$"
        require(re.search(pattern, toc, re.M) and re.search(pattern, packaged, re.M),
                f"Unexpected {field}; refusing to publish to a different project")
    directory.joinpath("notes.md").write_text(notes, encoding="utf-8")
    directory.joinpath("patches.json").write_text(json.dumps(retail_patches(interface)), encoding="utf-8")
    print("PASS: version-specific notes and independent Retail compatibility prepared")

def preflight(destination, version, directory):
    notes = directory.joinpath("notes.md").read_text(encoding="utf-8")
    patches = json.loads(directory.joinpath("patches.json").read_text())
    if destination == "curseforge":
        auth = ["X-Api-Token: " + token("CF_API_TOKEN")]
        versions = json_response(*request(CF_BASE + "/api/game/wow/versions", auth))
        data = dict(displayName=version, changelog=notes, changelogType="markdown",
                    releaseType="release", gameVersions=curse_version_ids(versions, patches))
    else:
        token("WAGO_API_TOKEN")
        versions = json_response(*request(WAGO_BASE + "/api/data/game"))
        data = dict(label=version, stability="stable", changelog=notes,
                    supported_retail_patches=wago_patches(versions, patches))
    directory.joinpath(destination + ".json").write_text(json.dumps(data), encoding="utf-8")
    print(f"PASS: {destination} exact patch metadata prepared (no upload)")

def upload(destination, version, directory):
    require(os.environ.get("GITHUB_RUN_ATTEMPT") == "1",
            "Do not rerun publishing; manually check the dashboard and dispatch a single-target recovery")
    if destination == "curseforge":
        url = CF_BASE + "/api/projects/17648/upload-file"
        headers = ["X-Api-Token: " + token("CF_API_TOKEN")]
        success = {200}
    else:
        url = WAGO_BASE + "/api/projects/RBKpWq6E/version"
        headers = ["Authorization: Bearer " + token("WAGO_API_TOKEN"), "Accept: application/json"]
        success = {200, 201}
    payload = directory / (destination + ".json")
    archive = directory / f"Accountant-{version}.zip"
    status, body = request(url, headers,
                           ["metadata=<" + str(payload), "file=@" + str(archive)])
    require(status in success,
            f"{destination} upload returned HTTP {status}; inspect dashboard before any retry")
    message = f"{destination}: accepted release {version} (HTTP {status})"
    if destination == "curseforge":
        receipt = json_response(status, body)
        require(isinstance(receipt.get("id"), int),
                "Missing CurseForge file ID; inspect dashboard before retrying")
        message += f", file ID {receipt['id']}"
    print(message)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as summary:
            summary.write(message + "\n")

def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="command", required=True)
    guard_parser = commands.add_parser("guard")
    guard_parser.add_argument("version")
    guard_parser.add_argument("destination", choices=["all", "github-only", "curseforge", "wago"])
    prep = commands.add_parser("prepare")
    prep.add_argument("version")
    prep.add_argument("directory", type=Path)
    for cmd in ["preflight", "upload"]:
        sub = commands.add_parser(cmd)
        sub.add_argument("destination", choices=["curseforge", "wago"])
        sub.add_argument("version")
        sub.add_argument("directory", type=Path)
    args = parser.parse_args()
    require(VERSION.fullmatch(args.version), "Expected numeric addon release version")
    if args.command == "guard":
        guard(args.version, args.destination)
    elif args.command == "prepare":
        prepare(args.version, args.directory)
    elif args.command == "preflight":
        preflight(args.destination, args.version, args.directory)
    else:
        upload(args.destination, args.version, args.directory)

if __name__ == "__main__":
    main()
