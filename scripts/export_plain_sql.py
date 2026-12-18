"""Exporta el pipeline dbt a SQL puro de DuckDB (sin Jinja) en sql/.

Para quien quiera leer o correr el SQL sin dbt (por ejemplo en DBeaver, como sugiere el desafío):
- sql/masterplop_completo.sql: un solo script que, ejecutado desde la raíz del repo, crea las tablas de
  mapeo (seeds), lee los CSV de data/raw/ y construye cada modelo en el orden del DAG de dbt.
- sql/NN_<modelo>.sql: la consulta de cada modelo por separado, en el mismo orden.

Se genera desde target/manifest.json (dbt compile), así el SQL puro nunca se desalinea del de dbt.
tests/python/test_plain_sql.py ejecuta el script completo en una base vacía y comprueba que las cifras
coinciden con las de dbt.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "sql"
DBT = ROOT / ".venv" / "bin" / "dbt"

HEADER = """-- {titulo}
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
"""


def compile_project() -> dict:
    subprocess.run([str(DBT), "--no-use-colors", "compile", "--profiles-dir", ".", "--quiet"],  # noqa: S603 (comando fijo, sin entrada externa)
                   cwd=ROOT, check=True)
    return json.loads((ROOT / "target" / "manifest.json").read_text(encoding="utf-8"))


def topo_order(manifest: dict) -> list[str]:
    nodes = {k: v for k, v in manifest["nodes"].items() if v["resource_type"] in ("model", "seed")}
    order: list[str] = []
    seen: set[str] = set()

    def visit(uid: str) -> None:
        if uid in seen or uid not in nodes:
            return
        seen.add(uid)
        for dep in sorted(nodes[uid]["depends_on"].get("nodes", [])):
            visit(dep)
        order.append(uid)

    for uid in sorted(nodes):
        visit(uid)
    return order


def strip_database(sql: str, database: str) -> str:
    # "masterplop"."kpis"."x" -> kpis.x : el script corre en cualquier base (también en memoria).
    sql = sql.replace(f'"{database}".', "")
    return re.sub(r'"([a-z_][a-z0-9_]*)"\."([a-z_][a-z0-9_]*)"', r"\1.\2", sql)


def seed_sql(node: dict) -> str:
    types = node["config"].get("column_types") or {}
    cols = ", ".join(f"'{c}': '{t.upper()}'" for c, t in types.items())
    path = f"seeds/{node['name']}.csv"
    read = f"read_csv('{path}', header = true, columns = {{{cols}}})" if cols else f"read_csv('{path}', header = true)"
    return f"create or replace table {node['schema']}.{node['name']} as\nselect * from {read};\n"


def main() -> int:
    manifest = compile_project()
    database = next(iter(manifest["nodes"].values()))["database"]
    OUT.mkdir(exist_ok=True)
    for old in OUT.glob("*.sql"):
        old.unlink()

    schemas: list[str] = []
    bloques: list[str] = []
    n = 0
    for uid in topo_order(manifest):
        node = manifest["nodes"][uid]
        if node["schema"] not in schemas:
            schemas.append(node["schema"])
        if node["resource_type"] == "seed":
            bloques.append(f"-- seed · {node['name']}\n" + seed_sql(node))
            continue
        n += 1
        body = strip_database(node["compiled_code"].strip().rstrip(";"), database)
        kind = "view" if node["config"]["materialized"] == "view" else "table"
        relation = f"{node['schema']}.{node['name']}"
        bloques.append(f"-- modelo · {relation} ({node['original_file_path']})\n"
                       f"create or replace {kind} {relation} as\n{body}\n;\n")
        titulo = f"{relation}: {node.get('description', '').strip().splitlines()[0] if node.get('description') else node['name']}"
        (OUT / f"{n:02d}_{node['name']}.sql").write_text(
            HEADER.format(titulo=titulo) + f"-- Fuente dbt: {node['original_file_path']}\n\n{body}\n;\n",
            encoding="utf-8")

    completo = HEADER.format(titulo="Pipeline completo de Masterplop en SQL puro (seeds → staging → marts → KPIs)")
    completo += "".join(f"create schema if not exists {s};\n" for s in schemas) + "\n"
    completo += "\n".join(bloques)
    completo += "\n-- Respuesta del reto principal\nselect * from kpis.kpi_cashback_resumen;\n"
    (OUT / "masterplop_completo.sql").write_text(completo, encoding="utf-8")
    print(f"OK → sql/masterplop_completo.sql y {n} consultas por modelo")
    return 0


if __name__ == "__main__":
    sys.exit(main())
