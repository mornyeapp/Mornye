"""Regenerate the optional Japanese readings table with Python 3.11+.

    pip install lindera==7.4.2
    python scripts/build_japanese_readings.py /path/to/downloads

Place lindera-ipadic-7.4.2.zip and lindera-unidic-cwj-7.4.2.zip from
https://github.com/lindera/lindera/releases/tag/v7.4.2 in that directory.
Only the generated gzip is shipped. See assets/licenses/romanization.txt.
"""

import argparse
import gzip
import hashlib
import re
import struct
import tempfile
import zipfile
from pathlib import Path

import lindera

VERSION = "7.4.2"
CHECKSUMS = {
    "ipadic": "351e03fb1b03381e61c44166dfb1b6b496c016a69d8c261b2cfe19d3a30b6446",
    "unidic-cwj": "9b91a5c7824869380748f7b4921215e66620cd46b18149a69d069478940a7dd7",
}
OUTPUT = (
    Path(__file__).resolve().parents[1]
    / "rust_backend/crates/mobile/data/japanese_readings.tsv.gz"
)


def archive(directory, name):
    path = directory / f"lindera-{name}-{VERSION}.zip"
    with path.open("rb") as source:
        if hashlib.file_digest(source, "sha256").hexdigest() != CHECKSUMS[name]:
            raise ValueError(f"Unexpected dictionary version or corrupt file: {path}")
    return zipfile.ZipFile(path)


def candidates(directory):
    # Lindera dictionary format v3 stores length-prefixed, NUL-separated
    # details. Use the inflected spelling and kana, not the lemma.
    forms = {}
    with archive(directory, "unidic-cwj") as data:
        with data.open("lindera-unidic-cwj/dict.words") as words:
            while size := words.read(4):
                fields = words.read(struct.unpack("<I", size)[0]).decode().split("\0")
                surface, kana = fields[8], fields[20]
                if not (
                    re.match("[一-龯々]", surface)
                    and re.search("[ぁ-ん]", surface)
                    and re.fullmatch("[ァ-ヶー]+", kana)
                ):
                    continue
                # Exclude ambiguous readings or parts of speech before filtering.
                entry = (fields[0], kana)
                if forms.setdefault(surface, entry) != entry:
                    forms[surface] = None
    for surface, entry in sorted(forms.items()):
        if entry and entry[0] in ("動詞", "形容詞"):
            yield surface, entry[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    if lindera.version() != VERSION:
        raise ValueError(f"Install lindera=={VERSION}")
    rows = []
    with tempfile.TemporaryDirectory() as tmp:
        with archive(args.directory, "ipadic") as data:
            data.extractall(tmp)
        builder = lindera.TokenizerBuilder()
        builder.set_dictionary(str(Path(tmp) / "lindera-ipadic"))
        builder.set_keep_whitespace(True)
        tokenizer = builder.build()
        for surface, kana in candidates(args.directory):
            # Match the runtime guard: IPADIC must lack a first-token reading.
            tokens = tokenizer.tokenize(surface)
            if not tokens:
                continue
            fields = tokens[0].to_dict()["details"] or []
            if len(fields) <= 7 or fields[7] in ("", "*"):
                rows.append(f"{surface}\t{kana}\n")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_bytes(gzip.compress("".join(rows).encode(), compresslevel=6, mtime=0))
    print(f"{len(rows)} readings, {OUTPUT.stat().st_size} bytes")


if __name__ == "__main__":
    main()
