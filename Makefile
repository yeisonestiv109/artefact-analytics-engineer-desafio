# Pipeline reproducible de punta a punta. Uso: `make all` (requiere los archivos en data/raw/).
PY      := .venv/bin/python
DBT     := .venv/bin/dbt --no-use-colors
DBTARGS := --profiles-dir .

.PHONY: help setup check-data profile build sql test lint dashboard all clean

help:            ## Lista los comandos
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

setup:           ## Crea el entorno virtual con versiones fijadas
	python3 -m venv .venv && .venv/bin/pip install -q -r requirements.txt

check-data:      ## Verifica que los archivos crudos existan y no estén alterados (SHA-256)
	$(PY) -I scripts/check_data.py

profile:         ## Perfil de calidad del CSV crudo (hallazgos H1–H9 de docs/decisiones.md)
	$(PY) -I scripts/profile_raw.py

build: check-data ## dbt: seeds + modelos + tests (data tests y unit tests) en orden del DAG
	$(DBT) build $(DBTARGS)

sql:             ## Exporta el SQL puro de DuckDB (sin Jinja) a sql/: se lee y se corre sin dbt (DBeaver)
	$(PY) -I scripts/export_plain_sql.py

test:            ## Reconciliación independiente en pandas contra los marts
	$(PY) -m pytest tests/python -q

lint:            ## Estilo SQL (sqlfluff + plantillas dbt) y Python (ruff)
	.venv/bin/sqlfluff lint models tests/sql macros
	.venv/bin/ruff check scripts dashboard tests/python

dashboard:       ## Genera dashboard/index.html desde los marts
	$(PY) -I dashboard/build_dashboard.py

all: build sql test dashboard ## Todo: datos → modelos → SQL puro → tests → dashboard

clean:           ## Borra artefactos generados
	rm -rf target logs masterplop.duckdb
