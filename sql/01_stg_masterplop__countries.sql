-- staging.stg_masterplop__countries: Países canónicos con ISO-3166 alfa-2 y subregión UN M49.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/staging/stg_masterplop__countries.sql

-- Catálogo de países canónicos (1 fila por país), derivado del seed de mapeo de grafías.

select distinct
    country_name,
    country_iso2,
    un_subregion,
    is_south_america
from seeds.country_mapping
;
