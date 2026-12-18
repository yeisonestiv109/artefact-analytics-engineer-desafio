-- Dimensión MCG: maestro oficial + ids observados en transacciones que no están en el maestro
-- (p. ej. 35), marcados con is_catalogued = false para gobierno de datos.

with catalogued as (

    select
mcg_id,
mcg_name,
true as is_catalogued
    from {{ ref('stg_masterplop__mcg') }}

),

observed_orphans as (

    select distinct
mcg_id,
mcg_name,
false as is_catalogued
    from {{ ref('int_transactions_enriched') }}
    where not is_mcg_catalogued

)

select * from catalogued
union all
select * from observed_orphans
