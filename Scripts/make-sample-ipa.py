"""Rebuild the non-installable inspection fixture. No executable or signing data."""
from pathlib import Path
import plistlib
import stat
import struct
import zipfile
import zlib


FIXTURE = Path(__file__).resolve().parents[1] / "Tests/JBCoreTests/Fixtures/Example.ipa"
INFO = {
    "CFBundleDisplayName": "Sample Reader",
    "CFBundleIdentifier": "org.example.reader",
    "CFBundlePackageType": "APPL",
    "CFBundleShortVersionString": "2.0",
    "CFBundleVersion": "7",
    "MinimumOSVersion": "16.0",
    "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60x60"]}},
}


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def icon():
    """Draw a geometric K over a blue gradient in an 8-bit RGBA PNG."""
    rows = bytearray()
    for y in range(120):
        rows.append(0)  # PNG filter type None
        for x in range(120):
            angle = abs(2 * y - 119)
            stem = 27 <= x < 43
            arms = 79 + angle <= 2 * x < 123 + angle
            if 25 <= y < 95 and (stem or arms):
                rows.extend((242, 249, 255, 255))
            else:
                rows.extend((25 + x // 3, 155 - y, 255 - y // 2, 255))
    header = struct.pack(">IIBBBBB", 120, 120, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def build():
    files = {
        "Info.plist": plistlib.dumps(INFO, fmt=plistlib.FMT_BINARY),
        "AppIcon60x60@2x.png": icon(),
    }
    with zipfile.ZipFile(FIXTURE, "w") as archive:
        for name, data in files.items():
            entry = zipfile.ZipInfo("Payload/Example.app/" + name, (2024, 1, 1, 0, 0, 0))
            entry.create_system = 3  # UNIX
            entry.external_attr = (stat.S_IFREG | 0o644) << 16
            archive.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED)


if __name__ == "__main__":
    build()
