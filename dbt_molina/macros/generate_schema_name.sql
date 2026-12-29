{#- Overrides dbt's default schema gluing so Snowflake builds exact 'CLINICAL' and 'MARTS' -#}
{%- macro generate_schema_name(custom_schema_name, node) -%}              {#- Built-in hook called automatically by dbt for every model -#}
    {%- set default_schema = target.schema -%}                            {#- Grabs fallback schema ('CLINICAL') from your profiles.yml -#}
    {%- if custom_schema_name is none -%}                                 {#- Check: did this model leave +schema blank? -#}
        {{ default_schema }}                                              {#- If blank, build inside the default schema ('CLINICAL') -#}
    {%- else -%}                                                          {#- Otherwise, if +schema WAS specified (e.g., CLINICAL or MARTS)... -#}
        {{ custom_schema_name | trim }}                                   {#- ...print that EXACT schema name cleanly with no extra spaces -#}
    {%- endif -%}                                                         {#- End the if/else condition -#}
{%- endmacro -%}                                                          {#- End the macro definition -#}