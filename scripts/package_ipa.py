#!/usr/bin/env python3
"""Package an unsigned iOS .app bundle into a SideStore-compatible pure-STORE .ipa."""

from __future__ import annotations

import argparse
import hashlib
import io
import os
import plistlib
import re
import stat
import struct
import sys
import tempfile
import time
import zipfile
from pathlib import Path
from typing import Any

REQUIRED_BG_TASK_ID = "moe.cong.mailbox.refresh"
REQUIRED_URL_SCHEME = "mailbox"
LOCAL_FILE_HEADER_FMT = "<4sHHHHHIIIHH"
LOCAL_FILE_HEADER_SIZE = struct.calcsize(LOCAL_FILE_HEADER_FMT)
INFO_PLIST_PATTERN = re.compile(r"^Payload/([^/]+\.app)/Info\.plist$")


class PackageError(RuntimeError):
    """Raised when Info.plist assertions or ZIP_STORED archive invariants fail."""


def _zip_date_time(mtime: float) -> tuple[int, int, int, int, int, int]:
    tm = time.localtime(mtime)
    dt = (tm.tm_year, tm.tm_mon, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec)
    if dt[0] < 1980:
        return (1980, 1, 1, 0, 0, 0)
    if dt[0] > 2107:
        return (2107, 12, 31, 23, 59, 58)
    return dt


def _make_zip_info(
    arcname: str,
    date_time: tuple[int, int, int, int, int, int],
    mode: int,
) -> zipfile.ZipInfo:
    zi = zipfile.ZipInfo(filename=arcname, date_time=date_time)
    zi.create_system = 3
    zi.compress_type = zipfile.ZIP_STORED
    zi.external_attr = (mode & 0xFFFF) << 16
    zi.extra = b""
    zi.flag_bits = 0
    return zi


def validate_info_plist(data: bytes, app_dir: Path | None = None) -> dict[str, Any]:
    try:
        parsed = plistlib.loads(data)
    except Exception as exc:
        raise PackageError(f"Failed to parse Info.plist: {exc}") from exc

    if not isinstance(parsed, dict):
        raise PackageError("Info.plist root must be a dictionary")

    storyboard = parsed.get("UILaunchStoryboardName")
    if storyboard != "LaunchScreen":
        raise PackageError(
            f"Invalid UILaunchStoryboardName: {storyboard!r} (expected 'LaunchScreen')"
        )

    compat = parsed.get("UIDesignRequiresCompatibility")
    if compat is not True:
        raise PackageError(
            f"Invalid UIDesignRequiresCompatibility: {compat!r} (expected True)"
        )

    bg_ids = parsed.get("BGTaskSchedulerPermittedIdentifiers")
    if not isinstance(bg_ids, list) or REQUIRED_BG_TASK_ID not in bg_ids:
        raise PackageError(
            f"Missing {REQUIRED_BG_TASK_ID!r} in BGTaskSchedulerPermittedIdentifiers: {bg_ids!r}"
        )

    url_types = parsed.get("CFBundleURLTypes")
    schemes: list[str] = []
    if isinstance(url_types, list):
        for entry in url_types:
            if isinstance(entry, dict):
                raw_schemes = entry.get("CFBundleURLSchemes")
                if isinstance(raw_schemes, list):
                    schemes.extend(s for s in raw_schemes if isinstance(s, str))
    if REQUIRED_URL_SCHEME not in schemes:
        raise PackageError(
            f"Missing {REQUIRED_URL_SCHEME!r} in CFBundleURLTypes/CFBundleURLSchemes: {url_types!r}"
        )

    executable = parsed.get("CFBundleExecutable")
    if not isinstance(executable, str) or not executable.strip():
        raise PackageError(f"Missing or empty CFBundleExecutable: {executable!r}")

    if app_dir is not None:
        exec_path = app_dir / executable
        if not exec_path.is_file():
            raise PackageError(f"Main executable not found at {exec_path}")

    return parsed


def _iter_bundle_entries(app_dir: Path, app_name: str, executable_rel: str) -> list[tuple[zipfile.ZipInfo, bytes]]:
    app_stat = os.lstat(app_dir)
    app_dt = _zip_date_time(app_stat.st_mtime)
    entries: list[tuple[zipfile.ZipInfo, bytes]] = [
        (_make_zip_info("Payload/", app_dt, 0o040755), b""),
        (_make_zip_info(f"Payload/{app_name}/", app_dt, 0o040755), b""),
    ]

    def walk_sorted(current_dir: Path, rel_prefix: str) -> None:
        children = sorted(
            (p for p in current_dir.iterdir() if p.name != ".DS_Store"),
            key=lambda p: p.name,
        )
        for child in children:
            rel_path = f"{rel_prefix}/{child.name}" if rel_prefix else child.name
            arc_base = f"Payload/{app_name}/{rel_path}"
            st = os.lstat(child)
            dt = _zip_date_time(st.st_mtime)

            if stat.S_ISLNK(st.st_mode):
                target = os.readlink(child).encode("utf-8")
                entries.append((_make_zip_info(arc_base, dt, 0o120777), target))
            elif stat.S_ISDIR(st.st_mode):
                entries.append((_make_zip_info(f"{arc_base}/", dt, 0o040755), b""))
                walk_sorted(child, rel_path)
            elif stat.S_ISREG(st.st_mode):
                is_exec = rel_path == executable_rel or bool(stat.S_IMODE(st.st_mode) & 0o111)
                mode = 0o100755 if is_exec else 0o100644
                entries.append((_make_zip_info(arc_base, dt, mode), child.read_bytes()))
            else:
                raise PackageError(f"Unsupported filesystem entry in app bundle: {child}")

    walk_sorted(app_dir, "")
    return entries


def verify_ipa(ipa_path: Path) -> dict[str, Any]:
    if not ipa_path.is_file():
        raise PackageError(f"IPA file not found: {ipa_path}")

    raw_bytes = ipa_path.read_bytes()
    if not raw_bytes:
        raise PackageError(f"IPA file is empty: {ipa_path}")

    try:
        zf = zipfile.ZipFile(io.BytesIO(raw_bytes), "r")
    except zipfile.BadZipFile as exc:
        raise PackageError(f"Invalid ZIP archive {ipa_path}: {exc}") from exc

    with zf:
        bad_member = zf.testzip()
        if bad_member is not None:
            raise PackageError(f"CRC failure in IPA entry: {bad_member}")

        infos = zf.infolist()
        if not infos:
            raise PackageError("IPA archive contains no entries")

        plist_matches: list[tuple[str, zipfile.ZipInfo]] = []
        by_name: dict[str, zipfile.ZipInfo] = {}
        for zi in infos:
            by_name[zi.filename] = zi
            m = INFO_PLIST_PATTERN.fullmatch(zi.filename)
            if m:
                plist_matches.append((m.group(1), zi))

        if len(plist_matches) != 1:
            raise PackageError(
                f"Expected exactly 1 Payload/*.app/Info.plist entry, found {len(plist_matches)}"
            )

        app_dir_name, plist_zi = plist_matches[0]
        plist_data = validate_info_plist(zf.read(plist_zi.filename))
        executable_name = plist_data["CFBundleExecutable"]
        exec_arcname = f"Payload/{app_dir_name}/{executable_name}"

        exec_zi = by_name.get(exec_arcname)
        if exec_zi is None:
            raise PackageError(f"Missing main executable entry: {exec_arcname}")
        exec_mode = (exec_zi.external_attr >> 16) & 0o170777
        if exec_mode != 0o100755:
            raise PackageError(
                f"Main executable {exec_arcname} mode must be 0o100755, got 0o{exec_mode:06o}"
            )

        for zi in infos:
            if zi.compress_type != zipfile.ZIP_STORED:
                raise PackageError(
                    f"Entry {zi.filename} uses compress_type={zi.compress_type}, expected ZIP_STORED (0)"
                )
            if zi.compress_size != zi.file_size:
                raise PackageError(
                    f"Entry {zi.filename} size mismatch: compress_size={zi.compress_size} != file_size={zi.file_size}"
                )
            if len(zi.extra) != 0:
                raise PackageError(
                    f"Entry {zi.filename} has non-empty central directory extra field ({len(zi.extra)} bytes)"
                )
            if (zi.flag_bits & 0x08) != 0:
                raise PackageError(
                    f"Entry {zi.filename} sets data descriptor flag bit 0x08 (flag_bits=0x{zi.flag_bits:x})"
                )

            if zi.header_offset + LOCAL_FILE_HEADER_SIZE > len(raw_bytes):
                raise PackageError(f"Truncated local file header for {zi.filename}")

            (
                sig,
                _ver,
                flags,
                method,
                _mtime,
                _mdate,
                _crc,
                csize,
                usize,
                _fn_len,
                extra_len,
            ) = struct.unpack_from(LOCAL_FILE_HEADER_FMT, raw_bytes, zi.header_offset)

            if sig != b"PK\x03\x04":
                raise PackageError(f"Bad local header signature for {zi.filename}: {sig!r}")
            if method != 0:
                raise PackageError(f"Local header method for {zi.filename} is {method}, expected 0")
            if extra_len != 0:
                raise PackageError(
                    f"Local header extra_len for {zi.filename} is {extra_len}, expected 0"
                )
            if (flags & 0x08) != 0:
                raise PackageError(
                    f"Local header flags for {zi.filename} set bit 0x08 (flags=0x{flags:x})"
                )
            if csize != usize or csize != zi.file_size:
                raise PackageError(
                    f"Local header size mismatch for {zi.filename}: csize={csize}, usize={usize}, expected={zi.file_size}"
                )

    return {
        "app_name": app_dir_name,
        "executable": executable_name,
        "entries": len(infos),
        "total_bytes": len(raw_bytes),
        "info_plist": plist_data,
    }


def package_app_to_ipa(app_dir: Path, output_ipa: Path) -> dict[str, Any]:
    if not app_dir.is_dir() or not app_dir.name.endswith(".app"):
        raise PackageError(f"Input must be an .app directory: {app_dir}")

    plist_path = app_dir / "Info.plist"
    if not plist_path.is_file():
        raise PackageError(f"Info.plist not found in {app_dir}")

    plist_data = validate_info_plist(plist_path.read_bytes(), app_dir=app_dir)
    executable_rel = plist_data["CFBundleExecutable"]
    entries = _iter_bundle_entries(app_dir, app_dir.name, executable_rel)

    output_ipa.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".tmp-", suffix=".ipa", dir=str(output_ipa.parent))
    os.close(fd)
    tmp_path = Path(tmp_name)

    try:
        with zipfile.ZipFile(tmp_path, "w", compression=zipfile.ZIP_STORED, allowZip64=False) as zf:
            for zi, data in entries:
                zf.writestr(zi, data, compress_type=zipfile.ZIP_STORED)
        summary = verify_ipa(tmp_path)
        os.replace(tmp_path, output_ipa)
        return summary
    except Exception:
        tmp_path.unlink(missing_ok=True)
        raise


def write_sha256_file(ipa_path: Path, sha256_path: Path) -> str:
    digest = hashlib.sha256(ipa_path.read_bytes()).hexdigest()
    sha256_path.parent.mkdir(parents=True, exist_ok=True)
    sha256_path.write_text(f"{digest}  {ipa_path.name}\n", encoding="utf-8")
    return digest


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Package an unsigned .app bundle into a pure ZIP_STORED .ipa or verify an existing .ipa."
    )
    parser.add_argument("--verify-only", metavar="IPA_PATH", help="Verify an existing .ipa without packaging")
    parser.add_argument("--sha256", metavar="SHA256_PATH", help="Write <hex>  <filename> SHA-256 checksum file")
    parser.add_argument("app_dir", nargs="?", help="Path to Payload .app bundle")
    parser.add_argument("output_ipa", nargs="?", help="Output .ipa file path")

    args = parser.parse_args(argv)

    try:
        if args.verify_only:
            if args.app_dir or args.output_ipa:
                parser.error("--verify-only cannot be combined with app_dir/output_ipa")
            ipa_path = Path(args.verify_only)
            summary = verify_ipa(ipa_path)
            if args.sha256:
                digest = write_sha256_file(ipa_path, Path(args.sha256))
                print(f"SHA256: {digest}")
            print(
                f"Verified pure-STORE IPA: {ipa_path} "
                f"(app={summary['app_name']}, exe={summary['executable']}, "
                f"entries={summary['entries']}, bytes={summary['total_bytes']})"
            )
            return 0

        if not args.app_dir or not args.output_ipa:
            parser.error("app_dir and output_ipa are required unless --verify-only is specified")

        app_dir = Path(args.app_dir)
        output_ipa = Path(args.output_ipa)
        summary = package_app_to_ipa(app_dir, output_ipa)
        print(
            f"Packaged and verified pure-STORE IPA: {output_ipa} "
            f"(app={summary['app_name']}, exe={summary['executable']}, "
            f"entries={summary['entries']}, bytes={summary['total_bytes']})"
        )
        if args.sha256:
            digest = write_sha256_file(output_ipa, Path(args.sha256))
            print(f"Wrote SHA256 ({digest}) to {args.sha256}")
        return 0
    except PackageError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
