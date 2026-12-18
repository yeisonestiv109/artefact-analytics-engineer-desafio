-- staging.stg_masterplop__mcg: Maestro de Merchant Category Groups.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/staging/stg_masterplop__mcg.sql

-- Maestro de Merchant Category Groups (seed versionado desde mcg_list.xlsx).

select
    cast(mcg_id as integer)  as mcg_id,
    trim(mcg_name)           as mcg_name
from seeds.mcg_list
;
