#!/usr/bin/env python3
"""Unit tests for scripts/package_ipa.py."""

from __future__ import annotations

import hashlib
import os
import plistlib
import struct
import tempfile
import unittest
import zipfile
from pathlib import Path

from package_ipa import PackageError, package_app_to_ipa, verify_ipa, write_sha256_file


def _valid_plist_dict(executable: str = "MailBox") -> dict:
    return {
        "CFBundleExecutable": executable,
        "CFBundleIdentifier": "moe.cong.mailbox",
        "UILaunchStoryboardName": "LaunchScreen",
        "UIDesignRequiresCompatibility": True,
        "BGTaskSchedulerPermittedIdentifiers": ["moe.cong.mailbox.refresh"],
        "CFBundleURLTypes": [
            {
                "CFBundleTypeRole": "Editor",
                "CFBundleURLName": "moe.cong.mailbox",
                "CFBundleURLSchemes": ["mailbox"],
            }
        ],
    }


def _create_sample_app(root: Path, plist_overrides: dict | None = None, exec_mode: int = 0o755) -> Path:
    app_dir = root / "MailBox.app"
    app_dir.mkdir(parents=True, exist_ok=True)

    plist_data = _valid_plist_dict()
    if plist_overrides:
        plist_data.update(plist_overrides)
    (app_dir / "Info.plist").write_bytes(plistlib.dumps(plist_data, fmt=plistlib.FMT_BINARY))

    exe_path = app_dir / "MailBox"
    exe_path.write_bytes(b"\xcf\xfa\xed\xfeMAILBOX_DUMMY_BIN")
    os.chmod(exe_path, exec_mode)

    (app_dir / "Assets.car").write_bytes(b"CAR_DATA_1234567890")
    (app_dir / ".DS_Store").write_bytes(b"should_be_ignored")

    sb_dir = app_dir / "LaunchScreen.storyboardc"
    sb_dir.mkdir()
    (sb_dir / "Info.plist").write_bytes(plistlib.dumps({"IB": True}, fmt=plistlib.FMT_BINARY))
    (sb_dir / ".DS_Store").write_bytes(b"ignored_nested")

    # Symlink entry inside bundle should be preserved as a ZIP symlink entry.
    os.symlink("Assets.car", app_dir / "AssetsLink")
    return app_dir


class PackageIpaTests(unittest.TestCase):
    def test_package_and_verify_roundtrip_with_sha256(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            app_dir = _create_sample_app(tmp_path)
            ipa_path = tmp_path / "dist" / "MailBox-abc1234.ipa"
            sha_path = tmp_path / "dist" / "MailBox-abc1234.ipa.sha256"

            summary = package_app_to_ipa(app_dir, ipa_path)
            self.assertEqual(summary["app_name"], "MailBox.app")
            self.assertEqual(summary["executable"], "MailBox")

            digest = write_sha256_file(ipa_path, sha_path)
            expected_digest = hashlib.sha256(ipa_path.read_bytes()).hexdigest()
            self.assertEqual(digest, expected_digest)
            self.assertEqual(sha_path.read_text(encoding="utf-8"), f"{expected_digest}  MailBox-abc1234.ipa\n")

            raw = ipa_path.read_bytes()
            with zipfile.ZipFile(ipa_path, "r") as zf:
                names = zf.namelist()
                self.assertIn("Payload/", names)
                self.assertIn("Payload/MailBox.app/", names)
                self.assertIn("Payload/MailBox.app/MailBox", names)
                self.assertIn("Payload/MailBox.app/LaunchScreen.storyboardc/", names)
                self.assertIn("Payload/MailBox.app/AssetsLink", names)
                self.assertFalse(any(name.endswith(".DS_Store") for name in names))

                for zi in zf.infolist():
                    self.assertEqual(zi.compress_type, zipfile.ZIP_STORED)
                    self.assertEqual(zi.extra, b"")
                    self.assertEqual(zi.create_system, 3)
                    self.assertEqual(zi.flag_bits & 0x08, 0)
                    sig, _ver, flags, method, _mt, _md, _crc, csize, usize, _fnl, exl = struct.unpack_from(
                        "<4sHHHHHIIIHH", raw, zi.header_offset
                    )
                    self.assertEqual(sig, b"PK\x03\x04")
                    self.assertEqual(flags & 0x08, 0)
                    self.assertEqual(method, 0)
                    self.assertEqual(exl, 0)
                    self.assertEqual(csize, usize)

                exec_info = zf.getinfo("Payload/MailBox.app/MailBox")
                self.assertEqual(exec_info.external_attr >> 16, 0o100755)
                assets_info = zf.getinfo("Payload/MailBox.app/Assets.car")
                self.assertEqual(assets_info.external_attr >> 16, 0o100644)
                dir_info = zf.getinfo("Payload/MailBox.app/")
                self.assertEqual(dir_info.external_attr >> 16, 0o040755)
                link_info = zf.getinfo("Payload/MailBox.app/AssetsLink")
                self.assertEqual(link_info.external_attr >> 16, 0o120777)
                self.assertEqual(zf.read("Payload/MailBox.app/AssetsLink"), b"Assets.car")

    def test_missing_required_info_plist_keys_fail(self) -> None:
        cases = [
            {"UILaunchStoryboardName": "Main"},
            {"UIDesignRequiresCompatibility": False},
            {"BGTaskSchedulerPermittedIdentifiers": ["moe.cong.other"]},
            {"CFBundleURLTypes": []},
            {"CFBundleURLTypes": [{"CFBundleURLSchemes": ["other"]}]},
        ]
        for overrides in cases:
            with self.subTest(overrides=overrides):
                with tempfile.TemporaryDirectory() as tmp:
                    tmp_path = Path(tmp)
                    app_dir = _create_sample_app(tmp_path, plist_overrides=overrides)
                    ipa_path = tmp_path / "out.ipa"
                    with self.assertRaises(PackageError):
                        package_app_to_ipa(app_dir, ipa_path)
                    self.assertFalse(ipa_path.exists())

    def test_verify_rejects_deflated_archive(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            ipa_path = tmp_path / "deflated.ipa"
            with zipfile.ZipFile(ipa_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
                zf.writestr(
                    "Payload/MailBox.app/Info.plist",
                    plistlib.dumps(_valid_plist_dict(), fmt=plistlib.FMT_BINARY),
                )
                zi = zipfile.ZipInfo("Payload/MailBox.app/MailBox")
                zi.external_attr = 0o100755 << 16
                zf.writestr(zi, b"ABCD" * 200, compress_type=zipfile.ZIP_DEFLATED)

            with self.assertRaises(PackageError) as ctx:
                verify_ipa(ipa_path)
            self.assertIn("ZIP_STORED", str(ctx.exception))

    def test_verify_rejects_extra_fields(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            ipa_path = tmp_path / "with-extra.ipa"
            with zipfile.ZipFile(ipa_path, "w", compression=zipfile.ZIP_STORED) as zf:
                zi_plist = zipfile.ZipInfo("Payload/MailBox.app/Info.plist")
                zi_plist.external_attr = 0o100644 << 16
                zi_plist.extra = b"\x55\x54\x05\x00\x03\x01\x02\x03\x04"
                zf.writestr(zi_plist, plistlib.dumps(_valid_plist_dict(), fmt=plistlib.FMT_BINARY))

                zi_exec = zipfile.ZipInfo("Payload/MailBox.app/MailBox")
                zi_exec.external_attr = 0o100755 << 16
                zf.writestr(zi_exec, b"BINARY")

            with self.assertRaises(PackageError) as ctx:
                verify_ipa(ipa_path)
            self.assertIn("extra", str(ctx.exception).lower())

    def test_verify_rejects_non_executable_main_binary(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            ipa_path = tmp_path / "nonexec.ipa"
            with zipfile.ZipFile(ipa_path, "w", compression=zipfile.ZIP_STORED) as zf:
                zi_plist = zipfile.ZipInfo("Payload/MailBox.app/Info.plist")
                zi_plist.external_attr = 0o100644 << 16
                zf.writestr(zi_plist, plistlib.dumps(_valid_plist_dict(), fmt=plistlib.FMT_BINARY))

                zi_exec = zipfile.ZipInfo("Payload/MailBox.app/MailBox")
                zi_exec.external_attr = 0o100644 << 16
                zf.writestr(zi_exec, b"BINARY")

            with self.assertRaises(PackageError) as ctx:
                verify_ipa(ipa_path)
            self.assertIn("0o100755", str(ctx.exception))


if __name__ == "__main__":
    unittest.main()
