-- Cashback de la campaña (por defecto: mayo 2024), 1 fila por tarjeta elegible con compras en el mes.
-- Reglas (docs/decisiones.md §4), todas parametrizadas con vars en dbt_project.yml:
--   tarjeta: tipo = Crédito y país de emisión = Chile
--   compra : dentro del mes, monto > 0 y país del COMERCIO distinto de Chile (ctry_mrch; NO se usa is_xb)
--   premio : LEAST(tasa × suma del mes, tope) por tarjeta

{% set month_start = "cast('" ~ var('cashback_month_start') ~ "' as date)" %}

with transactions as (

    select * from {{ ref('int_transactions_enriched') }}

),

-- Tarjetas del segmento de la campaña que compraron en el mes (en cualquier país).
-- Sirve como denominador: cuántas tarjetas del segmento podían ganar y cuántas ganaron.
segment_cards_in_month as (

    select distinct card_id
    from transactions
    where product_type = '{{ var("cashback_product_type") }}'
      and card_country = '{{ var("cashback_country") }}'
      and purchase_date >= {{ month_start }}
      and purchase_date <  {{ month_start }} + interval 1 month
      and is_valid_purchase

),

eligible_purchases as (

    select
        card_id,
        amount_usd
    from transactions
    where product_type = '{{ var("cashback_product_type") }}'
      and card_country = '{{ var("cashback_country") }}'
      -- Rango semiabierto [inicio, inicio + 1 mes): robusto aunque la fecha tuviera hora.
      and purchase_date >= {{ month_start }}
      and purchase_date <  {{ month_start }} + interval 1 month
      and is_valid_purchase
      and merchant_country <> '{{ var("cashback_country") }}'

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
    cast(coalesce(b.eligible_spend_usd, 0) * {{ var('cashback_rate') }} as decimal(18, 4))
                                                                  as cashback_uncapped_usd,
    cast(least(
        coalesce(b.eligible_spend_usd, 0) * {{ var('cashback_rate') }},
        {{ var('cashback_cap_usd') }}
    ) as decimal(18, 4))                                          as cashback_usd,
    coalesce(b.eligible_spend_usd, 0) * {{ var('cashback_rate') }} >= {{ var('cashback_cap_usd') }}
                                                                  as is_capped
from segment_cards_in_month as s
left join by_card as b
    on s.card_id = b.card_id
