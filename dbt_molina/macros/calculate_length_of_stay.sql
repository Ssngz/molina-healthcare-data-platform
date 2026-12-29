{#- Reusable clinical macro: calculates hospital Length of Stay (LOS) in fractional days -#}
{%- macro calculate_length_of_stay(admission_col, discharge_col) -%}
    CASE
        WHEN {{ discharge_col }} IS NULL                      THEN NULL  -- Patient still admitted (open stay); exclude from AVG(LOS)
        WHEN {{ discharge_col }} < {{ admission_col }}        THEN NULL  -- Guard against corrupt reverse timestamps
        ELSE ROUND(
            DATEDIFF('hour', {{ admission_col }}, {{ discharge_col }}) / 24.0,
            2
        )                                                                -- Exact fractional days (e.g., 6 hrs = 0.25 days)
    END
{%- endmacro -%}