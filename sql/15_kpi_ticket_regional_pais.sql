-- kpis.kpi_ticket_regional_pais: KPI 3 (detalle) · ticket promedio de crédito por país sudamericano de emisión × producto.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/kpis/kpi_ticket_regional_pais.sql

-- KPI 3 (detalle) · Ticket promedio de crédito por producto × país sudamericano de emisión.
-- Grano: país de emisión × producto.

select
    c.card_country,
    c.product_name,
    count(*)                         as transactions,
    sum(f.amount_usd)                as total_spend_usd,
    round(avg(f.amount_usd), 2)      as avg_ticket_usd
from core.fct_transactions as f
inner join core.dim_cards as c
    on f.card_id = c.card_id
where f.is_valid_purchase
  and c.product_type = 'Crédito'
  and c.is_card_country_south_america
group by c.card_country, c.product_name
order by c.card_country, c.product_name
;
