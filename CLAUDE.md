# CLAUDE.md — Memoria del proyecto (Desafío Analytics Engineer · Artefact · cliente ficticio Masterplop)

Contexto para agentes de IA (Claude Code) y personas que retomen el trabajo. Mantener corto y vigente.

## Qué es
Pipeline dbt + DuckDB que limpia `db_transac.csv` (2,4 M transacciones de tarjetas, ene–jun 2024) y calcula
5 indicadores + el costo de una campaña de cashback (mayo 2024). Entregables: SQL, justificación (README),
dashboard (`dashboard/index.html`) y AI log (`docs/ai_log.md`).

## Comandos (siempre desde la raíz, con `.venv`)
- `make setup` → venv con versiones fijadas · `make check-data` → verifica SHA-256 de `data/raw/`
- `make build` → `dbt build` (seeds + modelos + data tests + unit tests) · `make test` → reconciliación pandas
- `make lint` → sqlfluff + ruff · `make dashboard` → regenera el HTML · `make all` → todo
- Cambiar campaña sin tocar SQL: `dbt build --profiles-dir . --vars '{cashback_month_start: "2024-06-01"}'`

## Arquitectura (ver docs/decisiones.md)
`source (CSV, all_varchar)` → `staging` (tipar + normalizar con seeds, views) → `intermediate` (enriquecer,
flags, cashback por tarjeta) → `marts/core` (fct_transactions, dim_cards, dim_mcg, dim_countries) →
`marts/kpis` (1 modelo por indicador). Los KPIs leen SOLO de `core`.

## Reglas de negocio que NO se deben romper
- Compra válida = `amount_usd > 0` (los 2.400 negativos se excluyen del gasto, no se borran).
- `is_xb` NO es confiable. Internacional = país tarjeta ≠ país comercio. El cashback usa `merchant_country`.
- MCG 35 no está en el maestro: LEFT JOIN + "No catalogado". Nunca INNER JOIN contra `dim_mcg` antes de agregar.
- "País" en KPIs = país de emisión (`card_country`); se expone `country_basis = merchant` como sensibilidad.
- Cashback: `LEAST(0.07 × gasto del mes en el extranjero, 50)` por tarjeta; pagado = redondeo a centavos.
- Montos en DECIMAL, nunca DOUBLE, para sumas monetarias.

## Resultados de referencia (si cambian, algo se rompió)
Cashback: 178.608,88 USD pagados · 4.029 tarjetas · 2.681 topadas. fct_transactions = 2.400.000 filas.

## Convenciones
- SQL en minúsculas, CTEs `import → lógica → final`, un `select` final explícito, comentarios en español
  explicando el *por qué*. Estilo validado por `make lint`.
- Nombres: `stg_<fuente>__<entidad>`, `int_<entidad>_<verbo>`, `fct_`/`dim_`, `kpi_`/`mart_`.
- Todo modelo nuevo lleva YAML con descripción y tests de grano (`unique` / `unique_combination`).
- Grafía nueva en la fuente → agregar fila al seed, no `CASE WHEN` en SQL.

## Seguridad
- `data/raw/` y `*.duckdb` están en `.gitignore`: no versionar datos del cliente ni IDs/enlaces de su Drive.
- Sin secretos en el repo. Telemetría de dbt desactivada (`flags.send_anonymous_usage_stats: false`).
- No publicar, subir a GitHub ni enviar correos sin aprobación explícita del autor.
