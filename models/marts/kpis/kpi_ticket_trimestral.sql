-- KPI 2 · Ticket Trimestral: gasto promedio por tarjeta de CRÉDITO activa en el trimestre.
-- = gasto total del trimestre / tarjetas de crédito distintas con compras (D7).
-- Grano: trimestre.

select
    f.purchase_year_quarter,
    count(distinct f.card_id)                                  as active_credit_cards,
    count(*)                                                   as transactions,
    sum(f.amount_usd)                                          as total_spend_usd,
    round(sum(f.amount_usd) / count(distinct f.card_id), 2)    as avg_spend_per_card_usd
from {{ ref('fct_transactions') }} as f
inner join {{ ref('dim_cards') }} as c
    on f.card_id = c.card_id
where f.is_valid_purchase
  and c.product_type = 'Crédito'
group by f.purchase_year_quarter
order by f.purchase_year_quarter
