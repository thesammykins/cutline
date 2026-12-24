#!/usr/bin/env python3
"""Verify the staged Windows release zip before CI uploads it.

Checks the package layout, relative documentation links, PE subsystem and
embedded resources, version consistency across package.blood and the platform
metadata, and that Cutline.exe contains no log4cplus dependency or strings.
"""

from __future__ import annotations

import argparse
import hashlib
import plistlib
import re
import struct
import sys
import zipfile
from pathlib import Path, PurePosixPath

REPO_ROOT = Path(__file__).resolve().parent.parent

REQUIRED_ENTRIES = {
    "Cutline/Cutline.exe",
    "Cutline/README.md",
    "Cutline/LICENSE",
    "Cutline/docs/FCM_COMPAT.md",
    "Cutline/docs/MATS.md",
    "Cutline/docs/USB.md",
    "Cutline/docs/USB_PROTOCOL.md",
    "Cutline/docs/USB_WINDOWS.md",
    "Cutline/docs/WINDOWS_TROUBLESHOOTING.md",
    "Cutline/docs/assets/cutline.png",
    "Cutline/drivers/windows/README.md",
    "Cutline/drivers/windows/cutline-scanncut.cat",
    "Cutline/drivers/windows/cutline-scanncut.inf",
    "Cutline/drivers/windows/cutline-signing.cer",
    "Cutline/drivers/windows/install-driver.ps1",
}

MARKDOWN_LINK = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")


def fail(message: str) -> None:
    raise SystemExit(f"verify_windows_zip: {message}")


def package_version() -> str:
    text = (REPO_ROOT / "package.blood").read_text(encoding="utf-8")
    match = re.search(r'version:\s*"([^"]+)"', text)
    if not match:
        fail("could not read version from package.blood")
    return match.group(1)


def check_version_sources(version: str) -> None:
    plist_path = REPO_ROOT / "packaging/macos/Info.plist"
    with plist_path.open("rb") as handle:
        plist = plistlib.load(handle)
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        if plist.get(key) != version:
            fail(f"Info.plist {key} is {plist.get(key)!r}, expected {version!r}")

    rc_path = REPO_ROOT / "packaging/windows/cutline.rc"
    rc_text = rc_path.read_text(encoding="utf-8")
    numeric = re.search(r"FILEVERSION\s+(\d+),(\d+),(\d+),(\d+)", rc_text)
    if not numeric:
        fail("cutline.rc is missing FILEVERSION")
    rc_version = ".".join(numeric.groups()[:3])
    if rc_version != version:
        fail(f"cutline.rc FILEVERSION is {rc_version}, expected {version}")
    for key in ("FileVersion", "ProductVersion"):
        match = re.search(rf'VALUE "{key}", "([^"]+)"', rc_text)
        if not match or match.group(1) != version:
            fail(f"cutline.rc {key} does not match {version}")


def u16(data: bytes, offset: int) -> int:
    return struct.unpack_from("<H", data, offset)[0]


def u32(data: bytes, offset: int) -> int:
    return struct.unpack_from("<I", data, offset)[0]


def resource_blobs(data: bytes, rsrc_va: int, rsrc_raw: int, entry_offset: int) -> list[bytes]:
    """Collect leaf resource data below one type entry."""
    blobs: list[bytes] = []

    def walk(directory_rel: int, depth: int) -> None:
        if depth > 6:
            fail("resource tree is unexpectedly deep")
        directory = rsrc_raw + directory_rel
        named = u16(data, directory + 12)
        ids = u16(data, directory + 14)
        for index in range(named + ids):
            entry = directory + 16 + index * 8
            offset = u32(data, entry + 4)
            if offset & 0x80000000:
                walk(offset & 0x7FFFFFFF, depth + 1)
            else:
                data_entry = rsrc_raw + offset
                data_rva = u32(data, data_entry)
                size = u32(data, data_entry + 4)
                file_offset = data_rva - rsrc_va + rsrc_raw
                if file_offset < 0 or file_offset + size > len(data):
                    fail("resource data points outside Cutline.exe")
                blobs.append(data[file_offset : file_offset + size])

    walk(entry_offset & 0x7FFFFFFF, 1)
    return blobs


def check_executable(exe: bytes, version: str) -> None:
    if len(exe) < 0x100 or exe[:2] != b"MZ":
        fail("Cutline.exe is not a PE executable")
    pe = u32(exe, 0x3C)
    if exe[pe : pe + 4] != b"PE\0\0":
        fail("Cutline.exe is missing the PE signature")
    coff = pe + 4
    sections = u16(exe, coff + 2)
    optional_size = u16(exe, coff + 16)
    optional = coff + 20
    magic = u16(exe, optional)
    if magic == 0x20B:
        subsystem = u16(exe, optional + 68)
        pe_kind = "PE32+ x86-64"
    elif magic == 0x10B:
        subsystem = u16(exe, optional + 64)
        pe_kind = "PE32"
    else:
        fail(f"unsupported PE optional-header magic 0x{magic:X}")
    if subsystem != 2:
        fail(f"Cutline.exe subsystem is {subsystem}, expected 2 (Windows GUI)")

    rsrc_va = rsrc_raw = None
    section_table = optional + optional_size
    for index in range(sections):
        header = section_table + index * 40
        name = exe[header : header + 8].rstrip(b"\0")
        if name == b".rsrc":
            rsrc_va = u32(exe, header + 12)
            rsrc_raw = u32(exe, header + 20)
            break
    if rsrc_va is None or rsrc_raw is None:
        fail("Cutline.exe has no .rsrc section")

    root = rsrc_raw
    named = u16(exe, root + 12)
    ids = u16(exe, root + 14)
    types: dict[int, int] = {}
    for index in range(named + ids):
        entry = root + 16 + index * 8
        name_or_id = u32(exe, entry)
        if name_or_id & 0x80000000:
            continue
        types[name_or_id] = u32(exe, entry + 4)

    for type_id, label in ((3, "RT_ICON"), (14, "RT_GROUP_ICON"), (16, "RT_VERSION"), (24, "RT_MANIFEST")):
        if type_id not in types:
            fail(f"Cutline.exe is missing {label} ({type_id}) resources")

    if not resource_blobs(exe, rsrc_va, rsrc_raw, types[3]):
        fail("Cutline.exe has an empty RT_ICON resource")
    group_blobs = resource_blobs(exe, rsrc_va, rsrc_raw, types[14])
    if not group_blobs or len(group_blobs[0]) < 6:
        fail("Cutline.exe has an empty RT_GROUP_ICON resource")
    icon_count = u16(group_blobs[0], 4)
    if icon_count < 1:
        fail("Cutline.exe icon group has no frames")

    version_blobs = resource_blobs(exe, rsrc_va, rsrc_raw, types[16])
    if not version_blobs:
        fail("Cutline.exe has an empty RT_VERSION resource")
    if version.encode("utf-16le") not in version_blobs[0]:
        fail(f"Cutline.exe version resource does not contain {version!r}")
    if "Cutline".encode("utf-16le") not in version_blobs[0]:
        fail("Cutline.exe version resource does not name Cutline")

    manifest_blobs = resource_blobs(exe, rsrc_va, rsrc_raw, types[24])
    if not manifest_blobs:
        fail("Cutline.exe has an empty RT_MANIFEST resource")
    manifest = manifest_blobs[0].decode("utf-8", errors="replace")
    for marker in ("asInvoker", "PerMonitorV2", "longPathAware"):
        if marker not in manifest:
            fail(f"Cutline.exe manifest is missing {marker}")

    for needle in ("log4cplus", "No appenders could be found"):
        if needle.encode("ascii") in exe or needle.encode("utf-16le") in exe:
            fail(f"Cutline.exe contains unexpected text: {needle}")

    print(f"PE OK: {pe_kind}, subsystem 2 (GUI), {icon_count} icon frames, version {version}")


def check_markdown_links(entries: dict[str, bytes]) -> int:
    checked = 0
    for name, payload in entries.items():
        if not name.endswith(".md"):
            continue
        text = payload.decode("utf-8")
        base = PurePosixPath(name).parent
        for raw_target in MARKDOWN_LINK.findall(text):
            target = raw_target.strip().split(" ", 1)[0].strip("<>")
            if not target or target.startswith("#"):
                continue
            if re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", target):
                continue
            target = target.split("#", 1)[0]
            if not target:
                continue
            resolved = PurePosixPath(PurePosixPath(*base.parts, target).as_posix()).as_posix()
            while "/../" in f"/{resolved}/":
                resolved = re.sub(r"/[^/]+/\.\./", "/", f"/{resolved}/")[1:-1]
            resolved = resolved.lstrip("./")
            if resolved not in entries:
                fail(f"broken link in {name}: {raw_target} -> {resolved}")
            checked += 1
    return checked


def verify(zip_path: Path, version: str) -> str:
    with zipfile.ZipFile(zip_path) as archive:
        bad = archive.testzip()
        if bad is not None:
            fail(f"corrupt zip entry: {bad}")
        infos = archive.infolist()
        names = [info.filename for info in infos if not info.is_dir()]
        if len(names) != len(set(names)):
            fail("zip contains duplicate entries")
        for name in names:
            pure = PurePosixPath(name)
            if pure.is_absolute() or ".." in pure.parts or "\\" in name:
                fail(f"unsafe zip entry name: {name}")
            if name.startswith("Cutline.exe"):
                fail("zip has a root-level Cutline.exe instead of Cutline/Cutline.exe")
            if name.lower().endswith(".dll"):
                fail(f"zip unexpectedly bundles a DLL: {name}")
        actual = set(names)
        missing = REQUIRED_ENTRIES - actual
        extra = actual - REQUIRED_ENTRIES
        if missing:
            fail(f"missing zip entries: {', '.join(sorted(missing))}")
        if extra:
            fail(f"unexpected zip entries: {', '.join(sorted(extra))}")

        entries = {info.filename: archive.read(info) for info in infos if not info.is_dir()}
        check_executable(entries["Cutline/Cutline.exe"], version)
        links = check_markdown_links(entries)
        if len(entries) != len(REQUIRED_ENTRIES):
            fail("entry count mismatch")
        print(f"Zip OK: {len(entries)} entries under Cutline/, {links} local Markdown links resolved")
    return hashlib.sha256(zip_path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", type=Path, help="staged cutline-windows-x86_64.zip")
    parser.add_argument("--sha256-out", type=Path, help="write '<hex>  <filename>' to this file")
    args = parser.parse_args()

    if not args.zip.is_file():
        fail(f"zip not found: {args.zip}")
    version = package_version()
    check_version_sources(version)
    digest = verify(args.zip.resolve(), version)
    if args.sha256_out:
        args.sha256_out.write_text(f"{digest}  {args.zip.name}\n", encoding="utf-8")
    print(f"versions OK: {version} (package.blood, Info.plist, cutline.rc)")
    print(f"SHA-256 {digest}  {args.zip.name}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, zipfile.BadZipFile, ValueError) as error:
        fail(str(error))
