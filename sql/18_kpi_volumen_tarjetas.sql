-- kpis.kpi_volumen_tarjetas: KPI 1 · Volumen: tarjetas distintas con ≥ 1 compra válida, por tipo y trimestre.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/kpis/kpi_volumen_tarjetas.sql

-- KPI 1 · Volumen: cantidad de tarjetas distintas, por tipo, con ≥ 1 compra válida en cada trimestre.
-- Grano: tipo de tarjeta × trimestre.

select
    c.product_type,
    f.purchase_year_quarter,
    count(distinct f.card_id)        as active_cards
from core.fct_transactions as f
inner join core.dim_cards as c
    on f.card_id = c.card_id
where f.is_valid_purchase
group by c.product_type, f.purchase_year_quarter
order by f.purchase_year_quarter, c.product_type
;
