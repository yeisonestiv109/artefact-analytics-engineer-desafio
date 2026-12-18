-- core.dim_mcg: Maestro MCG + ids huérfanos observados (is_catalogued = false).
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/core/dim_mcg.sql

-- Dimensión MCG: maestro oficial + ids observados en transacciones que no están en el maestro
-- (p. ej. 35), marcados con is_catalogued = false para gobierno de datos.

with catalogued as (

    select mcg_id, mcg_name, true as is_catalogued
    from staging.stg_masterplop__mcg

),

observed_orphans as (

    select distinct mcg_id, mcg_name, false as is_catalogued
    from intermediate.int_transactions_enriched
    where not is_mcg_catalogued

)

select * from catalogued
union all
select * from observed_orphans
;
