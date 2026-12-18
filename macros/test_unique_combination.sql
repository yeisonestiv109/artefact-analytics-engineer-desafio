{#
  Test genérico propio (sin depender de paquetes externos como dbt_utils):
  falla si una combinación de columnas se repite, es decir, si el grano declarado no se cumple.
#}
{% test unique_combination(model, columns) %}

select {{ columns | join(', ') }}, count(*) as n_rows
from {{ model }}
group by {{ columns | join(', ') }}
having count(*) > 1

{% endtest %}
