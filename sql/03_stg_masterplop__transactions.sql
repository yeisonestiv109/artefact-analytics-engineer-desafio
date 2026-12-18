-- staging.stg_masterplop__transactions: Transacciones tipadas y con grafías normalizadas. 1 fila por fila de db_transac.csv (sin filtros).
-- Generado por scripts/export_plain_sql.py desde dbt (no editar a mano: editar models/ y volver a generar).
-- SQL puro de DuckDB. Ejecutar desde la raíz del repositorio, con los archivos del desafío en data/raw/.
-- Fuente dbt: models/staging/stg_masterplop__transactions.sql

-- Staging de transacciones: 1 fila por fila de la fuente (sin filtros).
-- Responsabilidad: tipar, renombrar y normalizar grafías. No aplica reglas de negocio.

with source as (

    select * from read_csv('data/raw/db_transac.csv', header = true, all_varchar = true)

),

product_type_map as (

    select * from seeds.product_type_mapping

),

country_map as (

    select * from seeds.country_mapping

),

typed as (

    select
        -- La fuente no trae ID. Las 12 columnas crudas identifican la fila (0 duplicados exactos,
        -- protegido con test unique). md5 da una llave determinística y reproducible.
        md5(concat_ws('|',
            card_id, product_name, product_type, amt, is_xb, is_contactless,
            prch_date, prch_time, ctry_card, ctry_mrch, mrch, mcg_id
        ))                                                  as transaction_id,

        trim(card_id)                                       as card_id,
        trim(product_name)                                  as product_name,
        trim(product_type)                                  as product_type_raw,

        -- Montos con 1 decimal en la fuente: DECIMAL evita errores de punto flotante en sumas.
        cast(amt as decimal(18, 2))                         as amount_usd,

        cast(is_xb as integer) = 1                          as is_xb_flag_raw,
        cast(is_contactless as integer) = 1                 as is_contactless,

        -- Dos formatos de fecha, ambos día-primero (verificado en el perfil: día ≤ 31, mes ≤ 6).
        cast(coalesce(
            try_strptime(trim(prch_date), '%d/%m/%Y'),
            try_strptime(trim(prch_date), '%d-%m-%Y')
        ) as date)                                          as purchase_date,
        trim(prch_date)                                     as purchase_date_raw,

        -- Dos separadores de hora: "hh:mm:ss" y "hh.mm.ss".
        try_cast(replace(trim(prch_time), '.', ':') as time) as purchase_time,
        trim(prch_time)                                     as purchase_time_raw,

        trim(ctry_card)                                     as card_country_raw,
        trim(ctry_mrch)                                     as merchant_country_raw,
        trim(mrch)                                          as merchant_name,
        cast(mcg_id as integer)                             as mcg_id

    from source

)

select
    typed.transaction_id,
    typed.card_id,
    typed.product_name,
    typed.product_type_raw,
    ptm.product_type,
    typed.amount_usd,
    typed.is_xb_flag_raw,
    typed.is_contactless,
    typed.purchase_date,
    typed.purchase_date_raw,
    typed.purchase_time,
    typed.purchase_time_raw,
    typed.card_country_raw,
    card_ctry.country_name                                  as card_country,
    typed.merchant_country_raw,
    mrch_ctry.country_name                                  as merchant_country,
    typed.merchant_name,
    typed.mcg_id

from typed
-- LEFT JOIN: una grafía sin mapear queda en NULL y el test not_null falla (fail loud),
-- en vez de perder filas en silencio como haría un INNER JOIN.
left join product_type_map as ptm
    on typed.product_type_raw = ptm.product_type_raw
left join country_map as card_ctry
    on typed.card_country_raw = card_ctry.country_raw
left join country_map as mrch_ctry
    on typed.merchant_country_raw = mrch_ctry.country_raw
;
