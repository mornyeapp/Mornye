"""Build Mornye's compact dictionary with Python 3.11+ (maintainers only).

    python scripts/build_ipadic.py /path/to/lindera-ipadic-7.4.2.zip

Use the prebuilt ZIP from https://github.com/lindera/lindera/releases/tag/v7.4.2.
The app ships the generated archive and assets/licenses/romanization.txt.
"""

import argparse
import hashlib
import struct
import zipfile
from pathlib import Path

SHA256 = "351e03fb1b03381e61c44166dfb1b6b496c016a69d8c261b2cfe19d3a30b6446"
OUTPUT = Path(__file__).resolve().parents[1] / "rust_backend/crates/mobile/data/ipadic.zip"
U32 = struct.Struct("<I")


def compact(words, offsets):
    # Lindera format v3. Keep every word ID and all segmentation costs.
    # native_japanese.rs reads POS, kind, kana and pronunciation. Only the
    # copula check uses a base form, and only for auxiliary verbs.
    data = bytearray()
    index = bytearray()
    seen = {}
    for (start,) in U32.iter_unpack(offsets):
        (size,) = U32.unpack_from(words, start)
        start += U32.size
        fields = words[start:start + size].split(b"\0")
        if len(fields) != 9:
            raise ValueError("Unexpected IPADIC feature layout")
        fields[2:6] = [b""] * 4
        if fields[0] != "助動詞".encode():
            fields[6] = b""
        record = b"\0".join(fields)
        if record not in seen:
            seen[record] = len(data)
            data.extend(U32.pack(len(record)))
            data.extend(record)
        index.extend(U32.pack(seen[record]))
    return data, index


def main(source):
    with source.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != SHA256:
            raise ValueError("Expected the original Lindera IPADIC 7.4.2 archive")
    with zipfile.ZipFile(source) as archive:
        files = {
            Path(name).name: archive.read(name)
            for name in archive.namelist()
            if not name.endswith("/")
        }
    files["dict.words"], files["dict.wordsidx"] = compact(
        files["dict.words"], files["dict.wordsidx"]
    )
    # Use fixed timestamps and order for reproducible archives.
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(OUTPUT, "w") as archive:
        for name, data in sorted(files.items()):
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            archive.writestr(info, data, zipfile.ZIP_DEFLATED, compresslevel=6)
    print(f"{len(files['dict.wordsidx']) // 4} words, {OUTPUT.stat().st_size} bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    main(parser.parse_args().source)
