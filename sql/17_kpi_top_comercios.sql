-- kpis.kpi_top_comercios: KPI 4 · Top Comercios: % del gasto total por MCG, con ranking e indicador is_top_10.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/kpis/kpi_top_comercios.sql

-- KPI 4 · Top Comercios: % del gasto total por MCG y ranking.
-- Denominador = gasto válido TOTAL (incluye el MCG no catalogado, D5), así los % no se inflan.
-- Se entregan todos los MCG con is_top_10 para que el dashboard muestre el Top 10 y el resto.
-- Grano: MCG.

with spend_by_mcg as (

    select
        m.mcg_id,
        m.mcg_name,
        m.is_catalogued,
        sum(f.amount_usd)                    as total_spend_usd
    from core.fct_transactions as f
    inner join core.dim_mcg as m
        on f.mcg_id = m.mcg_id
    where f.is_valid_purchase
    group by m.mcg_id, m.mcg_name, m.is_catalogued

),

ranked as (

    select
        *,
        total_spend_usd / sum(total_spend_usd) over ()     as spend_share,
        rank() over (order by total_spend_usd desc)         as spend_rank
    from spend_by_mcg

)

select
    spend_rank,
    mcg_id,
    mcg_name,
    is_catalogued,
    total_spend_usd,
    round(spend_share * 100, 2)          as spend_share_pct,
    round(sum(spend_share) over (order by spend_rank rows between unbounded preceding and current row) * 100, 2)
                                         as cumulative_share_pct,
    spend_rank <= 10                     as is_top_10
from ranked
order by spend_rank
;
