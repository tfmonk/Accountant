"""Validate an Accountant package and its release metadata without uploading it."""
import argparse
import re
from pathlib import Path, PurePosixPath
from zipfile import ZipFile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")
FORBIDDEN = {".github", ".vscode", ".git", ".gitignore", ".gitattributes",
             ".editorconfig", ".luacheckrc", ".pkgmeta", ".env", "tests",
             "__pycache__", "savedvariables", "wtf"}
REQUIRED = {"Accountant.toc", "Accountant.lua", "AccountantData.lua",
            "Accountant.xml", "Bindings.xml", "Locale/Locales.xml",
            "Artwork/AccountantButton.blp"}

def require(condition, message):
    if not condition:
        raise SystemExit(message)

def metadata(toc, changelog, tag=None):
    def field(name):
        matches = re.findall(r"^## " + re.escape(name) + r":\s*([^\r\n]+)", toc, re.M)
        require(len(matches) == 1, f"Expected exactly one TOC {name}")
        return matches[0].strip()
    version = field("Version")
    require(VERSION.fullmatch(version), f"Invalid addon version: {version}")
    interface = field("Interface")
    require(re.fullmatch(r"[0-9]{6}(?:\s*,\s*[0-9]{6})*", interface),
            f"Invalid Retail interface metadata: {interface}")
    require(re.search(r"^##\s+v?\s*" + re.escape(version) + r"\s*$", changelog, re.M),
            f"Missing changelog heading for {version}")
    if tag:
        require(VERSION.fullmatch(tag) and tag == version,
                f"Release tag {tag!r} does not match addon version {version!r}")
    return version, interface

def check_zip(path, version, interface, tag):
    with ZipFile(path) as archive:
        require(archive.testzip() is None, "Corrupt ZIP")
        names = set()
        folded = set()
        for member in archive.infolist():
            raw = member.filename
            parts = PurePosixPath(raw).parts
            require(parts and parts[0] == "Accountant" and ".." not in parts
                    and "\\" not in raw and not raw.startswith("/"),
                    f"Invalid ZIP entry: {raw}")
            require(not any(part.lower() in FORBIDDEN or part.lower().endswith(".lua.bak")
                            for part in parts[1:]), f"Excluded content in ZIP: {raw}")
            if not member.is_dir():
                name = "/".join(parts[1:])
                require(name and name not in names, f"Duplicate or invalid entry: {raw}")
                require(name.casefold() not in folded, f"Case-colliding ZIP entry: {raw}")
                folded.add(name.casefold())
                names.add(name)
        for file in REQUIRED:
            require(file in names, f"Missing required file: {file}")
        def read(file):
            require(file in names, f"Missing referenced file (case-sensitive): {file}")
            return archive.read("Accountant/" + file).decode("utf-8-sig")
        toc = read("Accountant.toc")
        packed_version, packed_interface = metadata(
            toc, (ROOT / "ChangeLog.md").read_text(encoding="utf-8-sig"), tag)
        require((packed_version, packed_interface) == (version, interface),
                "Packaged TOC metadata differs from source")
        seen = set()
        def verify_reference(file):
            file = file.replace("\\", "/")
            require(file in names, f"Missing referenced file (case-sensitive): {file}")
            if file.lower().endswith(".xml") and file not in seen:
                seen.add(file)
                parent = PurePosixPath(file).parent
                for element in ET.fromstring(read(file)).iter():
                    kind = element.tag.rsplit("}", 1)[-1]
                    target = element.get("file")
                    if kind in {"Include", "Script"} and target:
                        verify_reference(str(parent / target.replace("\\", "/")))
        for line in toc.splitlines():
            line = line.strip()
            if line and not line.startswith("#"):
                verify_reference(line)
        # Runtime references and all embedded library/locale manifests must exist.
        verify_reference("Bindings.xml")
        require(any(name.startswith("libs/") for name in names), "Missing embedded libraries")
        if tag:
            require(path.name == f"Accountant-{tag}.zip", f"Unexpected release ZIP name: {path.name}")
        print(f"PASS: {path.name} ({len(names)} files), TOC {version}, interface {interface}")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--tag", help="Exact stable release tag, when packaging a release")
    parser.add_argument("--zip", type=Path, help="Packager-generated ZIP to verify")
    args = parser.parse_args()
    version, interface = metadata(
        (ROOT / "Accountant.toc").read_text(encoding="utf-8-sig"),
        (ROOT / "ChangeLog.md").read_text(encoding="utf-8-sig"), args.tag)
    print(f"PASS: addon version {version}, independent Retail interface {interface}")
    if args.zip:
        check_zip(args.zip, version, interface, args.tag)

if __name__ == "__main__":
    main()
