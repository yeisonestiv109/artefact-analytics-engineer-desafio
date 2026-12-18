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
from {{ ref('int_cashback_by_card') }}
