{% macro warehouse_stats() %}
    {#-
        Invoked directly from the CLI, not by a model:
            dbt run-operation warehouse_stats
        Uses run_query() to talk to the warehouse from inside Jinja and
        log(info=True) to print — the standard pattern for admin/ops
        macros (grants, cleanups, backfills...).
    -#}
    {% if execute %}
        {% set tables_query %}
            select table_schema, table_name
            from information_schema.tables
            where table_type in ('BASE TABLE', 'VIEW')
              and table_schema not in ('information_schema')
            order by 1, 2
        {% endset %}

        {% set tables = run_query(tables_query) %}

        {{ log('relation'.ljust(45) ~ 'rows', info=True) }}
        {{ log('-' * 55, info=True) }}
        {% for row in tables.rows %}
            {% set relation = row[0] ~ '.' ~ row[1] %}
            {% set count_result = run_query('select count(*) from ' ~ relation) %}
            {{ log(relation.ljust(45) ~ count_result.columns[0].values()[0], info=True) }}
        {% endfor %}
    {% endif %}
{% endmacro %}
