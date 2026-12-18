-- Ninguna tarjeta puede recibir más que el tope ni un premio negativo.

select
    card_id,
    cashback_usd
from {{ ref('mart_cashback_tarjetas') }}
where cashback_usd > {{ var('cashback_cap_usd') }}
   or cashback_usd < 0
