"""El SQL puro de sql/ (sin dbt) reproduce exactamente las tablas de dbt.

Ejecuta sql/masterplop_completo.sql en una base DuckDB vacía en memoria y compara cada KPI contra
masterplop.duckdb, la base que construye `dbt build`. Si alguien cambia un modelo y no regenera sql/
(`make sql`), este test falla.
"""
from __future__ import annotations

import os

import duckdb
import pytest

from conftest import DB_PATH, RAW_CSV, ROOT

TABLAS = [
    "kpis.kpi_cashback_resumen",
    "kpis.kpi_cashback_sensibilidad",
    "kpis.kpi_volumen_tarjetas",
    "kpis.kpi_ticket_trimestral",
    "kpis.kpi_ticket_regional",
    "kpis.kpi_top_comercios",
    "kpis.kpi_adopcion_contactless",
]


@pytest.fixture(scope="module")
def plano() -> duckdb.DuckDBPyConnection:
    if not RAW_CSV.exists() or not DB_PATH.exists():
        pytest.skip("Faltan data/raw/ o masterplop.duckdb: correr make build antes.")
    script = (ROOT / "sql" / "masterplop_completo.sql").read_text(encoding="utf-8")
    cwd = os.getcwd()
    os.chdir(ROOT)  # el script usa rutas relativas a la raíz, como en DBeaver
    try:
        con = duckdb.connect(":memory:")
        con.execute(script).fetchall()  # el script termina con el select de la respuesta
    finally:
        os.chdir(cwd)
    return con


@pytest.mark.parametrize("tabla", TABLAS)
def test_sql_puro_igual_a_dbt(plano: duckdb.DuckDBPyConnection, tabla: str) -> None:
    dbt = duckdb.connect(str(DB_PATH), read_only=True)
    a = plano.sql(f"select * from {tabla}").df()
    b = dbt.sql(f"select * from {tabla}").df()
    dbt.close()
    orden = list(a.columns)
    a = a.sort_values(orden).reset_index(drop=True)
    b = b[orden].sort_values(orden).reset_index(drop=True)
    assert a.equals(b), f"{tabla}: el SQL puro no coincide con dbt"


def test_cashback_sql_puro(plano: duckdb.DuckDBPyConnection) -> None:
    costo, tarjetas, topadas = plano.sql(
        "select total_cost_usd, cards_impacted, cards_capped from kpis.kpi_cashback_resumen"
    ).fetchall()[0]
    assert (float(costo), tarjetas, topadas) == (178608.88, 4029, 2681)
