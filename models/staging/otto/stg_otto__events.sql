-- Staging layer: 1 raw source in, 1 clean, flat, renamed model out.
-- Convention: stg_<source>__<entity>. Nothing business-y happens here —
-- just unnesting, renaming, typing. Business logic belongs in marts.

with raw_sessions as (

    select * from {{ source('otto_raw', 'raw_sessions') }}

),

flattened as (

    select
        session          as session_id,
        unnest(events)   as event
    from raw_sessions

)

select
    session_id,
    event.aid                              as article_id,
    epoch_ms(cast(event.ts as bigint))     as occurred_at,
    event.type                             as event_type
from flattened
