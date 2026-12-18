"""Fixtures compartidos: datos crudos normalizados con pandas (implementación independiente de dbt)."""
from __future__ import annotations

import unicodedata
from pathlib import Path

import duckdb
import pandas as pd
import pytest

ROOT = Path(__file__).resolve().parents[2]
RAW_CSV = ROOT / "data" / "raw" / "db_transac.csv"
DB_PATH = ROOT / "masterplop.duckdb"

# Sudamérica según la subregión UN M49 (escrito a mano aquí a propósito: no se reutiliza el seed).
SOUTH_AMERICA = {"argentina", "bolivia", "brazil", "chile", "colombia", "ecuador", "paraguay", "peru", "uruguay"}


def _norm_country(value: str) -> str:
    """Quita tildes, pasa a minúsculas y unifica Brasil→brazil. Lógica distinta al seed de dbt."""
    s = unicodedata.normalize("NFKD", value).encode("ascii", "ignore").decode().strip().lower()
    return "brazil" if s == "brasil" else s


@pytest.fixture(scope="session")
def raw() -> pd.DataFrame:
    if not RAW_CSV.exists():
        pytest.skip(f"Falta {RAW_CSV}: ver data/README.md para obtener los archivos.")
    df = pd.read_csv(RAW_CSV, dtype=str, keep_default_na=False)
    df["amt"] = df["amt"].astype(float)
    df["date"] = pd.to_datetime(df["prch_date"].str.replace("-", "/", regex=False), format="%d/%m/%Y")
    df["quarter"] = df["date"].dt.year.astype(str) + "-Q" + df["date"].dt.quarter.astype(str)
    df["ptype"] = df["product_type"].map(
        lambda s: "credit" if unicodedata.normalize("NFKD", s).lower().startswith("cr") else "debit"
    )
    df["cc"] = df["ctry_card"].map(_norm_country)
    df["cm"] = df["ctry_mrch"].map(_norm_country)
    df["contactless"] = df["is_contactless"] == "1"
    df["valid"] = df["amt"] > 0
    return df


@pytest.fixture(scope="session")
def db():
    if not DB_PATH.exists():
        pytest.skip("Falta masterplop.duckdb: ejecute `make build` primero.")
    con = duckdb.connect(str(DB_PATH), read_only=True)
    yield con
    con.close()
