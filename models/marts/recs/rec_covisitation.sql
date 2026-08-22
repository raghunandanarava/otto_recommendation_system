-- RECOMMENDATIONS: classic co-visitation ("customers who viewed X also
-- viewed/bought Y"). Grain: (article_id, co_article_id) — top 20 co-articles
-- per article, scored by how often they appear in the same sessions,
-- with cart/order events weighted above clicks.
--
-- This was the backbone of most medal solutions in OTTO's Kaggle
-- competition — simple counting beats fancy models surprisingly often.

with events as (

    -- ephemeral ref: this becomes an inlined CTE, check target/compiled!
    select * from {{ ref('int_events__sequenced') }}

),

-- long sessions explode the pair count quadratically; keeping the most
-- recent 30 events per session bounds the join and favors recent intent
recent_events as (

    select distinct
        session_id,
        article_id,
        event_type
    from events
    where event_seq_desc <= 30

),

pairs as (

    select
        a.article_id                        as article_id,
        b.article_id                        as co_article_id,

        -- weight by the strength of the co-event
        sum(
            case b.event_type
                when 'orders' then 6
                when 'carts'  then 3
                else               1
            end
        )                                   as covisit_score,

        count(distinct a.session_id)        as n_common_sessions

    from recent_events as a
    inner join recent_events as b
        on  a.session_id  = b.session_id
        and a.article_id != b.article_id
    group by 1, 2

),

ranked as (

    select
        *,
        row_number() over (
            partition by article_id
            order by covisit_score desc, n_common_sessions desc, co_article_id
        ) as rec_rank

    from pairs

)

select
    article_id,
    co_article_id,
    covisit_score,
    n_common_sessions,
    rec_rank
from ranked
where rec_rank <= 20
