-- Dimensión tarjeta: 1 fila por card_id. Si una tarjeta tuviera atributos contradictorios
-- (dos tipos o dos países), habría 2 filas y el test unique de card_id fallaría.

select distinct
    card_id,
    product_name,
    product_type,
    card_country,
    card_country_iso2,
    is_card_country_south_america
from {{ ref('int_transactions_enriched') }}
