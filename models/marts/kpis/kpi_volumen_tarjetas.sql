-- KPI 1 · Volumen: cantidad de tarjetas distintas, por tipo, con ≥ 1 compra válida en cada trimestre.
-- Grano: tipo de tarjeta × trimestre.

select
    c.product_type,
    f.purchase_year_quarter,
    count(distinct f.card_id)        as active_cards
from {{ ref('fct_transactions') }} as f
inner join {{ ref('dim_cards') }} as c
    on f.card_id = c.card_id
where f.is_valid_purchase
group by c.product_type, f.purchase_year_quarter
order by f.purchase_year_quarter, c.product_type
