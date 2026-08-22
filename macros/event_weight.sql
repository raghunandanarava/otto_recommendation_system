{% macro event_weight(event_type_col) %}
    {#-
        MACRO = a reusable SQL fragment. The funnel weights (click=1,
        cart=3, order=6) used to be hardcoded inside rec_covisitation;
        as more models need them, one definition beats three copies.

        Compiles to a plain CASE expression — check target/compiled.
        (This comment block uses hyphen-flavored jinja delimiters for
        whitespace control, trimming blank lines around it. Fun fact:
        writing a closing jinja delimiter INSIDE a comment terminates
        it early and leaks the rest into your SQL — found out live.)
    -#}
    case {{ event_type_col }}
        when 'orders' then 6
        when 'carts'  then 3
        else               1
    end
{% endmacro %}
