-- Pipeline completo de Masterplop en SQL puro (seeds → staging → marts → KPIs)
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
create schema if not exists seeds;
create schema if not exists staging;
create schema if not exists intermediate;
create schema if not exists core;
create schema if not exists kpis;

-- seed · country_mapping
create or replace table seeds.country_mapping as
select * from read_csv('seeds/country_mapping.csv', header = true, columns = {'country_raw': 'VARCHAR', 'country_name': 'VARCHAR', 'country_iso2': 'VARCHAR', 'un_subregion': 'VARCHAR', 'is_south_america': 'BOOLEAN'});

-- modelo · staging.stg_masterplop__countries (models/staging/stg_masterplop__countries.sql)
create or replace view staging.stg_masterplop__countries as
-- Catálogo de países canónicos (1 fila por país), derivado del seed de mapeo de grafías.

select distinct
    country_name,
    country_iso2,
    un_subregion,
    is_south_america
from seeds.country_mapping
;

-- seed · mcg_list
create or replace table seeds.mcg_list as
select * from read_csv('seeds/mcg_list.csv', header = true, columns = {'mcg_id': 'INTEGER', 'mcg_name': 'VARCHAR'});

-- modelo · staging.stg_masterplop__mcg (models/staging/stg_masterplop__mcg.sql)
create or replace view staging.stg_masterplop__mcg as
-- Maestro de Merchant Category Groups (seed versionado desde mcg_list.xlsx).

select
    cast(mcg_id as integer)  as mcg_id,
    trim(mcg_name)           as mcg_name
from seeds.mcg_list
;

-- seed · product_type_mapping
create or replace table seeds.product_type_mapping as
select * from read_csv('seeds/product_type_mapping.csv', header = true, columns = {'product_type_raw': 'VARCHAR', 'product_type': 'VARCHAR'});

-- modelo · staging.stg_masterplop__transactions (models/staging/stg_masterplop__transactions.sql)
create or replace view staging.stg_masterplop__transactions as
-- Staging de transacciones: 1 fila por fila de la fuente (sin filtros).
-- Responsabilidad: tipar, renombrar y normalizar grafías. No aplica reglas de negocio.

with source as (

    select * from read_csv('data/raw/db_transac.csv', header = true, all_varchar = true)

),

product_type_map as (

    select * from seeds.product_type_mapping

),

country_map as (

    select * from seeds.country_mapping

),

typed as (

    select
        -- La fuente no trae ID. Las 12 columnas crudas identifican la fila (0 duplicados exactos,
        -- protegido con test unique). md5 da una llave determinística y reproducible.
        md5(concat_ws('|',
            card_id, product_name, product_type, amt, is_xb, is_contactless,
            prch_date, prch_time, ctry_card, ctry_mrch, mrch, mcg_id
        ))                                                  as transaction_id,

        trim(card_id)                                       as card_id,
        trim(product_name)                                  as product_name,
        trim(product_type)                                  as product_type_raw,

        -- Montos con 1 decimal en la fuente: DECIMAL evita errores de punto flotante en sumas.
        cast(amt as decimal(18, 2))                         as amount_usd,

        cast(is_xb as integer) = 1                          as is_xb_flag_raw,
        cast(is_contactless as integer) = 1                 as is_contactless,

        -- Dos formatos de fecha, ambos día-primero (verificado en el perfil: día ≤ 31, mes ≤ 6).
        cast(coalesce(
            try_strptime(trim(prch_date), '%d/%m/%Y'),
            try_strptime(trim(prch_date), '%d-%m-%Y')
        ) as date)                                          as purchase_date,
        trim(prch_date)                                     as purchase_date_raw,

        -- Dos separadores de hora: "hh:mm:ss" y "hh.mm.ss".
        try_cast(replace(trim(prch_time), '.', ':') as time) as purchase_time,
        trim(prch_time)                                     as purchase_time_raw,

        trim(ctry_card)                                     as card_country_raw,
        trim(ctry_mrch)                                     as merchant_country_raw,
        trim(mrch)                                          as merchant_name,
        cast(mcg_id as integer)                             as mcg_id

    from source

)

select
    typed.transaction_id,
    typed.card_id,
    typed.product_name,
    typed.product_type_raw,
    ptm.product_type,
    typed.amount_usd,
    typed.is_xb_flag_raw,
    typed.is_contactless,
    typed.purchase_date,
    typed.purchase_date_raw,
    typed.purchase_time,
    typed.purchase_time_raw,
    typed.card_country_raw,
    card_ctry.country_name                                  as card_country,
    typed.merchant_country_raw,
    mrch_ctry.country_name                                  as merchant_country,
    typed.merchant_name,
    typed.mcg_id

from typed
-- LEFT JOIN: una grafía sin mapear queda en NULL y el test not_null falla (fail loud),
-- en vez de perder filas en silencio como haría un INNER JOIN.
left join product_type_map as ptm
    on typed.product_type_raw = ptm.product_type_raw
left join country_map as card_ctry
    on typed.card_country_raw = card_ctry.country_raw
left join country_map as mrch_ctry
    on typed.merchant_country_raw = mrch_ctry.country_raw
;

-- modelo · intermediate.int_transactions_enriched (models/intermediate/int_transactions_enriched.sql)
create or replace view intermediate.int_transactions_enriched as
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

-- modelo · core.dim_cards (models/marts/core/dim_cards.sql)
create or replace table core.dim_cards as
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

-- modelo · core.dim_countries (models/marts/core/dim_countries.sql)
create or replace table core.dim_countries as
-- Dimensión país canónico (ISO-3166 alfa-2 y subregión UN M49).

select
    country_name,
    country_iso2,
    un_subregion,
    is_south_america
from staging.stg_masterplop__countries
;

-- modelo · core.dim_mcg (models/marts/core/dim_mcg.sql)
create or replace table core.dim_mcg as
-- Dimensión MCG: maestro oficial + ids observados en transacciones que no están en el maestro
-- (p. ej. 35), marcados con is_catalogued = false para gobierno de datos.

with catalogued as (

    select mcg_id, mcg_name, true as is_catalogued
    from staging.stg_masterplop__mcg

),

observed_orphans as (

    select distinct mcg_id, mcg_name, false as is_catalogued
    from intermediate.int_transactions_enriched
    where not is_mcg_catalogued

)

select * from catalogued
union all
select * from observed_orphans
;

-- modelo · core.fct_transactions (models/marts/core/fct_transactions.sql)
create or replace table core.fct_transactions as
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

-- modelo · intermediate.int_cashback_by_card (models/intermediate/int_cashback_by_card.sql)
create or replace view intermediate.int_cashback_by_card as
-- Cashback de la campaña (por defecto: mayo 2024), 1 fila por tarjeta elegible con compras en el mes.
-- Reglas (docs/decisiones.md §4), todas parametrizadas con vars en dbt_project.yml:
--   tarjeta: tipo = Crédito y país de emisión = Chile
--   compra : dentro del mes, monto > 0 y país del COMERCIO distinto de Chile (ctry_mrch; NO se usa is_xb)
--   premio : LEAST(tasa × suma del mes, tope) por tarjeta



with transactions as (

    select * from intermediate.int_transactions_enriched

),

-- Tarjetas del segmento de la campaña que compraron en el mes (en cualquier país).
-- Sirve como denominador: cuántas tarjetas del segmento podían ganar y cuántas ganaron.
segment_cards_in_month as (

    select distinct card_id
    from transactions
    where product_type = 'Crédito'
      and card_country = 'Chile'
      and purchase_date >= cast('2024-05-01' as date)
      and purchase_date <  cast('2024-05-01' as date) + interval 1 month
      and is_valid_purchase

),

eligible_purchases as (

    select
        card_id,
        amount_usd
    from transactions
    where product_type = 'Crédito'
      and card_country = 'Chile'
      -- Rango semiabierto [inicio, inicio + 1 mes): robusto aunque la fecha tuviera hora.
      and purchase_date >= cast('2024-05-01' as date)
      and purchase_date <  cast('2024-05-01' as date) + interval 1 month
      and is_valid_purchase
      and merchant_country <> 'Chile'

),

by_card as (

    select
        card_id,
        count(*)                                   as eligible_purchases,
        sum(amount_usd)                            as eligible_spend_usd
    from eligible_purchases
    group by card_id

)

select
    s.card_id,
    coalesce(b.eligible_purchases, 0)                             as eligible_purchases,
    coalesce(b.eligible_spend_usd, 0)                             as eligible_spend_usd,
    -- Cálculo exacto en DECIMAL (sin floats), luego tope por tarjeta sobre el total del mes.
    cast(coalesce(b.eligible_spend_usd, 0) * 0.07 as decimal(18, 4))
                                                                  as cashback_uncapped_usd,
    cast(least(
        coalesce(b.eligible_spend_usd, 0) * 0.07,
        50
    ) as decimal(18, 4))                                          as cashback_usd,
    coalesce(b.eligible_spend_usd, 0) * 0.07 >= 50
                                                                  as is_capped
from segment_cards_in_month as s
left join by_card as b
    on s.card_id = b.card_id
;

-- modelo · kpis.kpi_adopcion_contactless (models/marts/kpis/kpi_adopcion_contactless.sql)
create or replace table kpis.kpi_adopcion_contactless as
-- KPI 5 · Adopción Tecnológica: % del gasto pagado con contactless, por país, ordenado de mayor a menor.
-- country_basis = 'card' (país de emisión, principal, D8) | 'merchant' (país del comercio, sensibilidad).
-- Grano: base de país × país.

with purchases as (

    select
        c.card_country,
        f.merchant_country,
        f.amount_usd,
        f.is_contactless
    from core.fct_transactions as f
    inner join core.dim_cards as c
        on f.card_id = c.card_id
    where f.is_valid_purchase

),

by_basis as (

    select 'card' as country_basis, card_country as country_name, amount_usd, is_contactless
    from purchases

    union all

    select 'merchant' as country_basis, merchant_country as country_name, amount_usd, is_contactless
    from purchases

),

agg as (

    select
        country_basis,
        country_name,
        sum(amount_usd)                                        as total_spend_usd,
        sum(amount_usd) filter (where is_contactless)          as contactless_spend_usd
    from by_basis
    group by country_basis, country_name

)

select
    country_basis,
    rank() over (partition by country_basis order by contactless_spend_usd / total_spend_usd desc)
                                                               as adoption_rank,
    country_name,
    total_spend_usd,
    contactless_spend_usd,
    round(contactless_spend_usd / total_spend_usd * 100, 2)   as contactless_share_pct
from agg
order by country_basis, adoption_rank
;

-- modelo · kpis.mart_cashback_tarjetas (models/marts/kpis/mart_cashback_tarjetas.sql)
create or replace table kpis.mart_cashback_tarjetas as
-- Reto principal · detalle por tarjeta del cashback de la campaña (mayo 2024 por defecto).
-- Grano: tarjeta de crédito chilena con ≥ 1 compra válida en el mes.
-- cashback_paid_usd = premio redondeado a centavos (lo que efectivamente se abona).

select
    card_id,
    eligible_purchases,
    eligible_spend_usd,
    cashback_uncapped_usd,
    cashback_usd,
    round(cashback_usd, 2)           as cashback_paid_usd,
    is_capped,
    cashback_usd > 0                 as is_impacted
from intermediate.int_cashback_by_card
;

-- modelo · kpis.kpi_cashback_resumen (models/marts/kpis/kpi_cashback_resumen.sql)
create or replace table kpis.kpi_cashback_resumen as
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

-- modelo · kpis.kpi_cashback_sensibilidad (models/marts/kpis/kpi_cashback_sensibilidad.sql)
create or replace table kpis.kpi_cashback_sensibilidad as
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

-- modelo · kpis.kpi_ticket_regional (models/marts/kpis/kpi_ticket_regional.sql)
create or replace table kpis.kpi_ticket_regional as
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

-- modelo · kpis.kpi_ticket_regional_pais (models/marts/kpis/kpi_ticket_regional_pais.sql)
create or replace table kpis.kpi_ticket_regional_pais as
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

-- modelo · kpis.kpi_ticket_trimestral (models/marts/kpis/kpi_ticket_trimestral.sql)
create or replace table kpis.kpi_ticket_trimestral as
-- KPI 2 · Ticket Trimestral: gasto promedio por tarjeta de CRÉDITO activa en el trimestre.
-- = gasto total del trimestre / tarjetas de crédito distintas con compras (D7).
-- Grano: trimestre.

select
    f.purchase_year_quarter,
    count(distinct f.card_id)                                  as active_credit_cards,
    count(*)                                                   as transactions,
    sum(f.amount_usd)                                          as total_spend_usd,
    round(sum(f.amount_usd) / count(distinct f.card_id), 2)    as avg_spend_per_card_usd
from core.fct_transactions as f
inner join core.dim_cards as c
    on f.card_id = c.card_id
where f.is_valid_purchase
  and c.product_type = 'Crédito'
group by f.purchase_year_quarter
order by f.purchase_year_quarter
;

-- modelo · kpis.kpi_top_comercios (models/marts/kpis/kpi_top_comercios.sql)
create or replace table kpis.kpi_top_comercios as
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

-- modelo · kpis.kpi_volumen_tarjetas (models/marts/kpis/kpi_volumen_tarjetas.sql)
create or replace table kpis.kpi_volumen_tarjetas as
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

-- modelo · kpis.mart_data_quality (models/marts/kpis/mart_data_quality.sql)
create or replace table kpis.mart_data_quality as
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

-- Respuesta del reto principal
select * from kpis.kpi_cashback_resumen;
