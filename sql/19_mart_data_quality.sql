-- kpis.mart_data_quality: Hallazgos de calidad de datos cuantificados en cada corrida.
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/marts/kpis/mart_data_quality.sql

-- Reporte de calidad de datos: cada hallazgo del perfil (docs/decisiones.md §1) cuantificado y
-- recalculado en cada corrida. Si la fuente cambia, el dashboard lo muestra.
-- Grano: 1 fila por chequeo. Los conteos se calculan en una sola pasada y luego se pivotean a filas.

with enriched as (

    select
        e.*,
        s.product_type_raw,
        s.card_country_raw,
        s.merchant_country_raw,
        s.purchase_date_raw,
        s.purchase_time_raw
    from intermediate.int_transactions_enriched as e
    inner join staging.stg_masterplop__transactions as s
        on e.transaction_id = s.transaction_id

),

stats as (

    select
        count(*) as total_rows,
        count(*) filter (where product_type_raw <> product_type) as n_product_type_variant,
        count(*) filter (
            where card_country_raw <> card_country or merchant_country_raw <> merchant_country
        ) as n_country_variant,
        count(*) filter (where purchase_date_raw like '%-%') as n_date_dash,
        count(*) filter (where purchase_time_raw like '%.%') as n_time_dot,
        count(*) filter (where amount_usd < 0) as n_negative,
        sum(amount_usd) filter (where amount_usd < 0) as amt_negative,
        count(*) filter (where not is_mcg_catalogued) as n_mcg_orphan,
        sum(amount_usd) filter (where not is_mcg_catalogued and is_valid_purchase) as amt_mcg_orphan,
        count(*) filter (where is_xb_flag_raw <> is_cross_border) as n_xb_inconsistent
    from enriched

),

checks as (

    select
        1 as check_order,
        'Filas totales en la fuente' as check_name,
        'Completitud' as dq_dimension,
        total_rows as affected_rows,
        null::decimal(18, 2) as affected_amount_usd,
        'Base de todos los cálculos' as treatment
    from stats
    union all
    select
        2 as check_order,
        'product_type con grafía no canónica (Credit/Credito/Debit/Debito)' as check_name,
        'Consistencia' as dq_dimension,
        n_product_type_variant as affected_rows,
        null as affected_amount_usd,
        'Normalizado con seed product_type_mapping' as treatment
    from stats
    union all
    select
        3 as check_order,
        'País (tarjeta o comercio) con grafía no canónica' as check_name,
        'Consistencia' as dq_dimension,
        n_country_variant as affected_rows,
        null as affected_amount_usd,
        'Normalizado con seed country_mapping' as treatment
    from stats
    union all
    select
        4 as check_order,
        'Fecha en formato dd-mm-aaaa (vs dd/mm/aaaa)' as check_name,
        'Validez' as dq_dimension,
        n_date_dash as affected_rows,
        null as affected_amount_usd,
        'Parseado con try_strptime en ambos formatos (día primero)' as treatment
    from stats
    union all
    select
        5 as check_order,
        'Hora con separador "." (hh.mm.ss)' as check_name,
        'Validez' as dq_dimension,
        n_time_dot as affected_rows,
        null as affected_amount_usd,
        'Separador normalizado a ":"' as treatment
    from stats
    union all
    select
        6 as check_order,
        'Monto negativo (sin compra espejo)' as check_name,
        'Validez' as dq_dimension,
        n_negative as affected_rows,
        amt_negative as affected_amount_usd,
        'Excluido del gasto (is_valid_purchase = false); se conserva en fct_transactions' as treatment
    from stats
    union all
    select
        7 as check_order,
        'mcg_id ausente del maestro (MCG 35)' as check_name,
        'Integridad referencial' as dq_dimension,
        n_mcg_orphan as affected_rows,
        amt_mcg_orphan as affected_amount_usd,
        'LEFT JOIN + etiqueta "No catalogado"; incluido en el denominador del Top 10' as treatment
    from stats
    union all
    select
        8 as check_order,
        'is_xb contradice los países (no confiable)' as check_name,
        'Exactitud' as dq_dimension,
        n_xb_inconsistent as affected_rows,
        null as affected_amount_usd,
        'No se usa; internacional = país tarjeta ≠ país comercio' as treatment
    from stats

)

select
    checks.check_order,
    checks.check_name,
    checks.dq_dimension,
    checks.affected_rows,
    checks.affected_amount_usd,
    checks.treatment,
    round(checks.affected_rows * 100.0 / stats.total_rows, 2) as affected_pct
from checks
cross join stats
order by checks.check_order
;
