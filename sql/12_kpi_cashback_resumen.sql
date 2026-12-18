-- kpis.kpi_cashback_resumen: Reto cashback · respuesta ejecutiva (costo total y tarjetas impactadas). 1 fila.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/kpis/kpi_cashback_resumen.sql

-- Reto principal · respuesta ejecutiva: costo total del cashback y tarjetas impactadas.
-- Grano: 1 fila (la campaña).

select
    cast('2024-05-01' as date)             as campaign_month,
    0.07                                     as cashback_rate,
    50                                  as cashback_cap_usd,
    count(*)                                                       as segment_cards_active_in_month,
    count(*) filter (where is_impacted)                            as cards_impacted,
    count(*) filter (where is_capped)                              as cards_capped,
    sum(eligible_spend_usd)                                        as eligible_spend_usd,
    -- sin redondear por tarjeta; la tabla de sensibilidad redondea por tarjeta (USD 512.908,27)
    sum(cashback_uncapped_usd)                                     as cost_without_cap_usd,
    sum(cashback_paid_usd)                                         as total_cost_usd,
    sum(cashback_usd)                                              as total_cost_unrounded_usd,
    round(sum(cashback_paid_usd) / nullif(count(*) filter (where is_impacted), 0), 2)
                                                                   as avg_cashback_per_impacted_card_usd
from kpis.mart_cashback_tarjetas
;
