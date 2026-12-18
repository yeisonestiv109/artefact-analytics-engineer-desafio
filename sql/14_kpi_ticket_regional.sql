-- kpis.kpi_ticket_regional: KPI 3 · Ticket Regional: monto promedio por transacción de crédito, por producto, en Sudamérica. country_basis = card (principal: país de emisión) | merchant (sensibilidad: país del comercio).
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/kpis/kpi_ticket_regional.sql

-- KPI 3 · Ticket Regional: monto promedio por transacción de tarjetas de CRÉDITO, por producto,
-- en Sudamérica (subregión UN M49).
-- country_basis = 'card'     → país de emisión de la tarjeta (definición principal, D8)
-- country_basis = 'merchant' → país donde ocurrió la compra (sensibilidad)
-- Grano: base de país × producto.

with credit_purchases as (

    select
        c.product_name,
        f.amount_usd,
        c.is_card_country_south_america,
        f.is_merchant_country_south_america
    from core.fct_transactions as f
    inner join core.dim_cards as c
        on f.card_id = c.card_id
    where f.is_valid_purchase
      and c.product_type = 'Crédito'

),

by_basis as (

    select 'card' as country_basis, product_name, amount_usd
    from credit_purchases
    where is_card_country_south_america

    union all

    select 'merchant' as country_basis, product_name, amount_usd
    from credit_purchases
    where is_merchant_country_south_america

)

select
    country_basis,
    product_name,
    count(*)                         as transactions,
    sum(amount_usd)                  as total_spend_usd,
    round(avg(amount_usd), 2)        as avg_ticket_usd
from by_basis
group by country_basis, product_name
order by country_basis, product_name
;
