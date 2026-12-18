-- kpis.kpi_cashback_sensibilidad: Reto cashback · cuánto cambiaría el resultado con decisiones alternativas (incorrectas).
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/kpis/kpi_cashback_sensibilidad.sql

-- Reto principal · análisis de sensibilidad: cuánto cambia la respuesta si se toma una decisión distinta.
-- Sirve para justificar ante la gerencia por qué cada regla importa (README §Justificación).
-- Grano: 1 fila por escenario.





with segment as (

    select *
    from intermediate.int_transactions_enriched
    where product_type = 'Crédito'
      and card_country = 'Chile'
      and purchase_date >= cast('2024-05-01' as date)
      and purchase_date <  cast('2024-05-01' as date) + interval 1 month

),

scenarios as (

    select
        1 as scenario_order,
        'Escenario elegido: ctry_mrch ≠ Chile, solo compras > 0, tope por tarjeta' as scenario,
        card_id,
        amount_usd,
        true as apply_cap
    from segment
    where is_valid_purchase and merchant_country <> 'Chile'

    union all

    select
        2 as scenario_order,
        'Usar is_xb = 1 en vez de ctry_mrch' as scenario,
        card_id,
        amount_usd,
        true as apply_cap
    from segment
    where is_valid_purchase and is_xb_flag_raw

    union all

    select
        3 as scenario_order,
        'Sin tope de 50 USD por tarjeta' as scenario,
        card_id,
        amount_usd,
        false as apply_cap
    from segment
    where is_valid_purchase and merchant_country <> 'Chile'

    union all

    select
        4 as scenario_order,
        'Netear montos negativos como devoluciones' as scenario,
        card_id,
        amount_usd,
        true as apply_cap
    from segment
    where merchant_country <> 'Chile'

),

by_card as (

    select
        scenario_order,
        scenario,
        card_id,
        case
            when bool_and(apply_cap) then greatest(least(sum(amount_usd) * 0.07, 50), 0)
            else greatest(sum(amount_usd) * 0.07, 0)
        end                                                    as cashback_usd
    from scenarios
    group by scenario_order, scenario, card_id

),

summary as (

    select
        scenario_order,
        scenario,
        count(*) filter (where cashback_usd > 0)               as cards_impacted,
        sum(round(cashback_usd, 2))                            as total_cost_usd
    from by_card
    group by scenario_order, scenario

),

baseline as (

    select total_cost_usd as baseline_cost_usd
    from summary
    where scenario_order = 1

)

select
    summary.scenario_order,
    summary.scenario,
    summary.cards_impacted,
    summary.total_cost_usd,
    round((summary.total_cost_usd / baseline.baseline_cost_usd - 1) * 100, 2) as diff_vs_correct_pct
from summary
cross join baseline
order by summary.scenario_order
;
