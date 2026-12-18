-- core.dim_countries: dim_countries
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/core/dim_countries.sql

-- Dimensión país canónico (ISO-3166 alfa-2 y subregión UN M49).

select
    country_name,
    country_iso2,
    un_subregion,
    is_south_america
from staging.stg_masterplop__countries
;
