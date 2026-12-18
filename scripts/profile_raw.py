"""Perfil de calidad del CSV crudo, previo a modelar (DAMA-DMBOK: completitud, validez, consistencia,
unicidad, exactitud). Reproduce los hallazgos H1–H9 documentados en docs/decisiones.md §1.

Uso: make profile
"""
from __future__ import annotations

from pathlib import Path

import duckdb

CSV = Path(__file__).resolve().parents[1] / "data" / "raw" / "db_transac.csv"
NORM = "translate(replace({c}, 'Brasil', 'Brazil'), 'éáúÉ', 'eauE')"  # normalización mínima para el perfil


def show(con: duckdb.DuckDBPyConnection, title: str, sql: str) -> None:
    print(f"\n## {title}")
    print(con.sql(sql).df().to_string(index=False))


def main() -> None:
    con = duckdb.connect()
    # Todo como texto: el perfil debe ver los datos tal como vienen, sin inferencia de tipos.
    con.execute("create table r as select * from read_csv(?, header = true, all_varchar = true)", [str(CSV)])

    show(con, "Filas y tarjetas", "select count(*) filas, count(distinct card_id) tarjetas from r")
    show(con, "H1 · grafías de product_type", "select product_type, count(*) n from r group by 1 order by 2 desc")
    show(con, "H2 · grafías de país (tarjeta)", "select ctry_card, count(*) n from r group by 1 order by 1")
    show(con, "H3 · patrones de fecha", "select regexp_replace(prch_date, '[0-9]', '9', 'g') patron, count(*) n from r group by 1")
    show(con, "H3 · día/mes máximos por separador (día primero si el 1.º llega a 31)", """
        select case when prch_date like '%/%' then '/' else '-' end sep,
               max(split_part(replace(prch_date, '-', '/'), '/', 1)::int) max_parte_1,
               max(split_part(replace(prch_date, '-', '/'), '/', 2)::int) max_parte_2,
               min(split_part(replace(prch_date, '-', '/'), '/', 3)) anio_min,
               max(split_part(replace(prch_date, '-', '/'), '/', 3)) anio_max
        from r group by 1""")
    show(con, "H4 · patrones de hora", "select regexp_replace(prch_time, '[0-9]', '9', 'g') patron, count(*) n from r group by 1")
    show(con, "H5 · montos negativos", "select count(*) n, sum(amt::decimal(18,2)) monto from r where amt::decimal(18,2) < 0")
    show(con, "H5 · ¿tienen compra espejo (misma tarjeta, comercio y |monto|)?", """
        select count(*) con_espejo from r n
        where n.amt::decimal(18,2) < 0 and exists (
            select 1 from r p where p.card_id = n.card_id and p.mrch = n.mrch
              and p.amt::decimal(18,2) = -n.amt::decimal(18,2))""")
    show(con, "H6 · mcg_id fuera del maestro (1..25)", "select mcg_id, count(*) n from r where mcg_id::int > 25 group by 1")
    show(con, "H7 · is_xb vs países distintos (normalizados)", f"""
        select is_xb, {NORM.format(c='ctry_card')} <> {NORM.format(c='ctry_mrch')} paises_distintos, count(*) n
        from r group by all order by all""")
    show(con, "H8 · tarjetas con más de un tipo/producto/país", """
        select count(*) filter (where n_tipo > 1) multi_tipo, count(*) filter (where n_prod > 1) multi_producto,
               count(*) filter (where n_pais > 1) multi_pais
        from (select card_id, count(distinct lower(left(product_type, 2))) n_tipo,
                     count(distinct product_name) n_prod, count(distinct ctry_card) n_pais
              from r group by 1)""")
    show(con, "H9 · duplicados exactos", "select count(*) - (select count(*) from (select distinct * from r)) dup from r")


if __name__ == "__main__":
    main()
