-- Daily commercial performance. Grain: event_date.
-- Joins behavioral events to the synthetic price catalog — the model a
-- "revenue dashboard" would sit on (see the exposure in the YAML).

with events as (

    select * from {{ ref('fct_events') }}

),

prices as (

    select * from {{ ref('dim_article_prices') }}

),

priced_events as (

    select
        e.event_date,
        e.event_type,
        p.unit_price_eur,
        p.unit_price_eur * p.margin_pct as unit_margin_eur
    from events as e
    inner join prices as p using (article_id)

)

select
    event_date,

    count(*) filter (where event_type = 'clicks')   as n_clicks,
    count(*) filter (where event_type = 'carts')    as n_carts,
    count(*) filter (where event_type = 'orders')   as n_orders,

    round(sum(unit_price_eur)  filter (where event_type = 'orders'), 2) as gross_revenue_eur,
    round(sum(unit_margin_eur) filter (where event_type = 'orders'), 2) as gross_margin_eur,

    -- value still sitting in carts: naive abandoned-basket proxy
    round(sum(unit_price_eur)  filter (where event_type = 'carts'), 2)  as carted_value_eur

from priced_events
group by event_date
order by event_date
