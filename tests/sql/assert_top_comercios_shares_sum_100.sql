-- Los porcentajes de gasto por MCG deben sumar 100 % (± redondeo): el denominador es el total.

select sum(spend_share_pct) as total_pct
from {{ ref('kpi_top_comercios') }}
having abs(sum(spend_share_pct) - 100) > 0.05
