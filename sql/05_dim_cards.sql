-- core.dim_cards: 1 fila por tarjeta. El test unique detecta tarjetas con atributos contradictorios.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/core/dim_cards.sql

-- Dimensión tarjeta: 1 fila por card_id. Si una tarjeta tuviera atributos contradictorios
-- (dos tipos o dos países), habría 2 filas y el test unique de card_id fallaría.

select distinct
    card_id,
    product_name,
    product_type,
    card_country,
    card_country_iso2,
    is_card_country_south_america
from intermediate.int_transactions_enriched
;
