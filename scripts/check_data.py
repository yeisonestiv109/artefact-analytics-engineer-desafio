"""Verifica que los archivos crudos estén en data/raw/ y que su SHA-256 coincida con data/checksums.sha256.

Así cualquier persona que reproduzca el proyecto sabe que usa exactamente los mismos datos.
Los archivos NO se versionan (son del cliente y el CSV supera 100 MB); ver data/README.md.
"""
from __future__ import annotations

import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CHECKSUMS = ROOT / "data" / "checksums.sha256"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    errors = 0
    for line in CHECKSUMS.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        expected, rel = line.split(maxsplit=1)
        path = ROOT / rel
        if not path.exists():
            print(f"FALTA  {rel}  → copie el archivo del desafío a esa ruta (ver data/README.md)")
            errors += 1
        elif (actual := sha256(path)) != expected:
            print(f"DISTINTO {rel}\n  esperado {expected}\n  obtenido {actual}")
            errors += 1
        else:
            print(f"OK     {rel}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
