-- DIMENSION: one row per article. Grain: article_id.
-- Since OTTO ships no product catalog, the dimension is *derived* from
-- behavior — in a client project this is where you'd join real metadata.

with events as (

    select * from {{ ref('stg_otto__events') }}

)

select
    article_id,

    min(occurred_at)                                        as first_seen_at,
    max(occurred_at)                                        as last_seen_at,

    count(distinct session_id)                              as n_sessions,
    count(*) filter (where event_type = 'clicks')           as n_clicks,
    count(*) filter (where event_type = 'carts')            as n_carts,
    count(*) filter (where event_type = 'orders')           as n_orders,

    -- conversion proxies (guard the division!)
    round(
        n_orders / nullif(n_clicks, 0)::double, 4
    )                                                       as orders_per_click

from events
group by article_id
