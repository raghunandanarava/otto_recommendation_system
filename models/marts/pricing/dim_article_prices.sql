-- PRICING dimension. Grain: article_id.
--
-- OTTO ships no prices, so we synthesize a defensible catalog:
--   1. rank every article by popularity (percent_rank over n_sessions)
--   2. range-join the percentile into the price_tiers SEED
--   3. derive a DETERMINISTIC pseudo-random price inside the tier's range
--      (hash of article_id — same article, same price, every rebuild)
--
-- The interesting dbt bits: ref() works identically for seeds and
-- models (check the lineage graph), and a non-equi range join is plain
-- SQL — no special dbt feature needed.

with articles as (

    select
        article_id,
        n_orders,
        -- 0.0 = least popular article, 1.0 = most popular
        percent_rank() over (order by n_sessions, article_id) as popularity_pct
    from {{ ref('dim_articles') }}

),

tiers as (

    select * from {{ ref('price_tiers') }}

),

assigned as (

    select
        a.article_id,
        a.popularity_pct,
        t.tier,
        t.min_price_eur,
        t.max_price_eur,
        t.margin_pct
    from articles as a
    inner join tiers as t
        on  a.popularity_pct >= t.pop_pct_from
        and (a.popularity_pct < t.pop_pct_to or t.pop_pct_to = 1.00)

)

select
    article_id,
    tier                                as price_tier,
    round(popularity_pct, 4)            as popularity_pct,

    -- hash() is stable across runs -> reproducible "random" price
    round(
        min_price_eur
        + (max_price_eur - min_price_eur) * ((hash(article_id) % 1000) / 1000.0),
        2
    )                                   as unit_price_eur,

    margin_pct

from assigned
