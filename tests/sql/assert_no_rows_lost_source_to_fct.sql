-- Conservación de filas: la tabla de hechos debe tener exactamente las mismas filas que la fuente.
-- Detecta joins que dupliquen (fan-out) o filtren filas sin querer. Devuelve filas = falla.

select
    (select count(*) from {{ source('masterplop', 'db_transac') }}) as source_rows,
    (select count(*) from {{ ref('fct_transactions') }})           as fct_rows
where source_rows <> fct_rows
