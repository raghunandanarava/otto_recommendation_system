-- ANALYSES are dbt-aware SQL that is COMPILED but never run/materialized:
-- `dbt compile` renders this (ref() and all) into target/compiled/,
-- ready to paste into a BI tool or run ad hoc. Use them for exploratory
-- queries worth version-controlling without turning into models.
--
-- Question: which price tier actually earns the money — and does the
-- popularity-based tiering translate into conversion differences?

with per_article as (

    select
        p.price_tier,
        p.unit_price_eur,
        a.n_clicks,
        a.n_orders
    from {{ ref('dim_article_prices') }} as p
    inner join {{ ref('dim_articles') }} as a using (article_id)

)

select
    price_tier,
    count(*)                                            as n_articles,
    round(avg(unit_price_eur), 2)                       as avg_price_eur,
    sum(n_orders)                                       as total_orders,
    round(sum(n_orders * unit_price_eur), 2)            as est_revenue_eur,
    round(sum(n_orders)::double / nullif(sum(n_clicks), 0), 4)
                                                        as orders_per_click
from per_article
group by price_tier
order by est_revenue_eur desc
