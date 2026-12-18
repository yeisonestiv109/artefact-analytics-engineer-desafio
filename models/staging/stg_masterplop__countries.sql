-- Catálogo de países canónicos (1 fila por país), derivado del seed de mapeo de grafías.

select distinct
    country_name,
    country_iso2,
    un_subregion,
    is_south_america
from {{ ref('country_mapping') }}
