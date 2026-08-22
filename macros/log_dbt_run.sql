{% macro log_dbt_run(results) %}
    {#-
        on-run-end HOOK (wired up in dbt_project.yml): after every
        invocation, append one audit row per executed node. `results`
        is only available in on-run-end context.

        The `execute` guard matters: dbt parses every macro twice —
        once at parse time (execute=false, no warehouse!) and once at
        run time. Skipping the guard is a classic source of weird
        parse-time errors.
    -#}
    {% if execute and results | length > 0 %}

        create schema if not exists meta;
        create table if not exists meta.dbt_run_audit (
            invocation_id   varchar,
            finished_at     timestamp,
            node_id         varchar,
            status          varchar,
            execution_secs  double
        );

        insert into meta.dbt_run_audit values
        {% for result in results %}
            (
                '{{ invocation_id }}',
                current_timestamp,
                '{{ result.node.unique_id }}',
                '{{ result.status }}',
                {{ result.execution_time | round(2) }}
            ){{ "," if not loop.last }}
        {% endfor %};

    {% endif %}
{% endmacro %}
