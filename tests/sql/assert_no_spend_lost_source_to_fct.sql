-- Conservación del monto: la suma de montos en hechos = suma en la fuente (al centavo).

select
    (select sum(cast(amt as decimal(18, 2))) from {{ source('masterplop', 'db_transac') }}) as source_amount,
    (select sum(amount_usd) from {{ ref('fct_transactions') }})                            as fct_amount
where source_amount <> fct_amount
