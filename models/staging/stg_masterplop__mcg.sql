-- Maestro de Merchant Category Groups (seed versionado desde mcg_list.xlsx).

select
    cast(mcg_id as integer)  as mcg_id,
    trim(mcg_name)           as mcg_name
from {{ ref('mcg_list') }}
