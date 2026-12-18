-- Dimensión país canónico (ISO-3166 alfa-2 y subregión UN M49).

select
    country_name,
    country_iso2,
    un_subregion,
    is_south_america
from {{ ref('stg_masterplop__countries') }}
