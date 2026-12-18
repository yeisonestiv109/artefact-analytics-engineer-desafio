-- Toda tarjeta con premio debe ser de crédito, emitida en el país de la campaña.

select m.card_id
from {{ ref('mart_cashback_tarjetas') }} as m
inner join {{ ref('dim_cards') }} as c
    on m.card_id = c.card_id
where m.is_impacted
  and (c.product_type <> '{{ var("cashback_product_type") }}'
       or c.card_country <> '{{ var("cashback_country") }}')
