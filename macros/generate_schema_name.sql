{#
  Usa el nombre de schema configurado tal cual (staging, core, kpis...) en vez de
  concatenarlo con el schema del target ("main_staging"). Patrón documentado por dbt:
  https://docs.getdbt.com/docs/build/custom-schemas
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}{{ target.schema }}{%- else -%}{{ custom_schema_name | trim }}{%- endif -%}
{%- endmacro %}
