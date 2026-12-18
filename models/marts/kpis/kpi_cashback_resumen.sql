-- Reto principal · respuesta ejecutiva: costo total del cashback y tarjetas impactadas.
-- Grano: 1 fila (la campaña).

select
    cast('{{ var("cashback_month_start") }}' as date)             as campaign_month,
    {{ var('cashback_rate') }}                                     as cashback_rate,
    {{ var('cashback_cap_usd') }}                                  as cashback_cap_usd,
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
from {{ ref('mart_cashback_tarjetas') }}
