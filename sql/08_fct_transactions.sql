-- core.fct_transactions: Hechos de transacciones. Grano: 1 fila por transacción registrada en db_transac.csv. Incluye filas no válidas (monto ≤ 0) con is_valid_purchase = false.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/core/fct_transactions.sql

-- Tabla de hechos. Grano declarado (Kimball): 1 fila por transacción registrada en db_transac.csv.
-- Incluye filas no válidas (monto ≤ 0) con su flag: los indicadores filtran por is_valid_purchase.

select
    transaction_id,
    card_id,                         -- FK → dim_cards
    mcg_id,                          -- FK → dim_mcg
    purchase_date,
    purchase_time,
    purchase_year,
    purchase_quarter,
    purchase_year_quarter,
    purchase_month,
    merchant_name,
    merchant_country,                -- atributo degenerado (país donde ocurrió la compra)
    is_merchant_country_south_america,
    amount_usd,
    is_valid_purchase,
    is_contactless,
    is_cross_border,
    is_xb_flag_raw                   -- se conserva solo para auditoría (no confiable)
from intermediate.int_transactions_enriched
;
