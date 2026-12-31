{% macro drop_ci_schemas(pr_schema) %}
    {% set sql_refined %}
        DROP SCHEMA IF EXISTS MOLINA_REFINED_DB.{{ pr_schema }}_CLINICAL;
    {% endset %}
    {% set sql_analytics %}
        DROP SCHEMA IF EXISTS MOLINA_ANALYTICS_DB.{{ pr_schema }}_MARTS;
    {% endset %}
    {% do run_query(sql_refined) %}
    {% do run_query(sql_analytics) %}
    {{ log("Dropped temporary CI schemas for " ~ pr_schema, info=True) }}
{% endmacro %}