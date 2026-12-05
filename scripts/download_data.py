"""
Download the PKDD'99 Czech bank ("Berka") dataset into data/raw/.

The original challenge site is offline, so the files are taken from a
public GitHub mirror pinned to one commit, and every file is checked
against a SHA-256 hash. If a hash does not match, the script stops.

    python scripts/download_data.py
"""
from __future__ import annotations

import hashlib
import sys
import urllib.request
from pathlib import Path

MIRROR = ("https://raw.githubusercontent.com/ldaniel/R_Bank_Berka/"
          "06f32ce72b1df85eeff8556e0d9878f126c0e82f/data/")
RAW = Path(__file__).resolve().parents[1] / "data" / "raw"

SHA256 = {
    "account.asc":  "215f4bfcb2520ab8d41154f22b5b294050cc142bb0c7362b05ab6da4742432eb",
    "card.asc":     "a4531f8d48f21ed54ba994701547170eac156260fe5c781ec8e2063e1976ba25",
    "client.asc":   "2b2f5253f21418c4e1366051a988d5e184dd18d3f2159d28dd9fd086819c15e9",
    "disp.asc":     "77e08c0988473998abe8b1802446c7c1c1eccb76841c34295baa9b9fdc98d4cc",
    "district.asc": "d5422aa7326fde860b7285adee5e454d914f70900b66c6411528b2b8893ba0ce",
    "loan.asc":     "0cf9fbe7ec2ebb7a2547243d9af5f63f8c064e8f9982917cc000292bcee1fa1e",
    "order.asc":    "c1d909d5d8a56ce679646c3f56544053ecec4d9688e995758e7a58532e811d00",
    "trans.asc":    "111c70dc6626411d1d6547245c318b507e0c2892093f092d579468b71619bd3e",
}


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    RAW.mkdir(parents=True, exist_ok=True)
    for name, expected in SHA256.items():
        target = RAW / name
        if target.exists() and sha256(target) == expected:
            print(f"  ok        {name}")
            continue
        print(f"  download  {name} ...", flush=True)
        urllib.request.urlretrieve(MIRROR + name, target)
        if sha256(target) != expected:
            target.unlink()
            sys.exit(f"Checksum mismatch for {name}; file removed.")
    print(f"All 8 files verified in {RAW}")


if __name__ == "__main__":
    main()
