-- KPI 5 · Adopción Tecnológica: % del gasto pagado con contactless, por país, ordenado de mayor a menor.
-- country_basis = 'card' (país de emisión, principal, D8) | 'merchant' (país del comercio, sensibilidad).
-- Grano: base de país × país.

with purchases as (

    select
        c.card_country,
        f.merchant_country,
        f.amount_usd,
        f.is_contactless
    from {{ ref('fct_transactions') }} as f
    inner join {{ ref('dim_cards') }} as c
        on f.card_id = c.card_id
    where f.is_valid_purchase

),

by_basis as (

    select
'card' as country_basis,
card_country as country_name,
amount_usd,
is_contactless
    from purchases

    union all

    select
'merchant' as country_basis,
merchant_country as country_name,
amount_usd,
is_contactless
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
