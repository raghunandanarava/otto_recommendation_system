-- FACT table: one row per session. Grain: session_id.
-- "What is the grain of this table?" is the first question to answer
-- (and to be asked) about any mart.

with events as (

    select * from {{ ref('stg_otto__events') }}

)

select
    session_id,

    min(occurred_at)                                        as started_at,
    max(occurred_at)                                        as ended_at,
    date_diff('minute', min(occurred_at), max(occurred_at)) as duration_minutes,

    count(*)                                                as n_events,
    count(distinct article_id)                              as n_articles,
    count(*) filter (where event_type = 'clicks')           as n_clicks,
    count(*) filter (where event_type = 'carts')            as n_carts,
    count(*) filter (where event_type = 'orders')           as n_orders,

    -- did the session convert at all?
    count(*) filter (where event_type = 'orders') > 0       as is_converted,

    -- last article touched (duckdb: arg_max = value of col 1 where col 2 is max)
    arg_max(article_id, occurred_at)                        as last_article_id

from events
group by session_id
