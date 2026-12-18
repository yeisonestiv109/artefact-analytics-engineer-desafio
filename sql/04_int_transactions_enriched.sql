-- intermediate.int_transactions_enriched: Transacciones con MCG, región, trimestre y flags de negocio. Mismo grano que staging.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/intermediate/int_transactions_enriched.sql

-- Transacciones enriquecidas: agrega MCG, región del país emisor, trimestre y flags de negocio.
-- Grano: 1 fila por transacción (igual que staging; ningún filtro aquí).

with transactions as (

    select * from staging.stg_masterplop__transactions

),

mcg as (

    select * from staging.stg_masterplop__mcg

),

countries as (

    select * from staging.stg_masterplop__countries

)

select
    t.transaction_id,
    t.card_id,
    t.product_name,
    t.product_type,
    t.amount_usd,

    -- D4: una compra válida tiene monto > 0. Los negativos (0,1 %) no tienen compra espejo,
    -- así que no son devoluciones trazables; se conservan marcados y se excluyen del gasto.
    t.amount_usd > 0                                         as is_valid_purchase,

    t.is_contactless,
    t.is_xb_flag_raw,

    -- H7: is_xb no es confiable. "Internacional" se deriva comparando países normalizados.
    t.card_country <> t.merchant_country                     as is_cross_border,

    t.purchase_date,
    t.purchase_time,
    year(t.purchase_date)                                    as purchase_year,
    quarter(t.purchase_date)                                 as purchase_quarter,
    concat(year(t.purchase_date), '-Q', quarter(t.purchase_date)) as purchase_year_quarter,
    cast(date_trunc('month', t.purchase_date) as date)       as purchase_month,

    t.card_country,
    card_c.country_iso2                                      as card_country_iso2,
    card_c.is_south_america                                  as is_card_country_south_america,
    t.merchant_country,
    mrch_c.is_south_america                                  as is_merchant_country_south_america,

    t.merchant_name,
    t.mcg_id,
    -- D5: el MCG 35 no está en el maestro. LEFT JOIN + etiqueta explícita para no perder gasto.
    coalesce(mcg.mcg_name, 'No catalogado (MCG ' || t.mcg_id || ')') as mcg_name,
    mcg.mcg_id is not null                                   as is_mcg_catalogued

from transactions as t
left join mcg
    on t.mcg_id = mcg.mcg_id
left join countries as card_c
    on t.card_country = card_c.country_name
left join countries as mrch_c
    on t.merchant_country = mrch_c.country_name
;
