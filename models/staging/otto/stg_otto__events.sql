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
    -- SURROGATE KEY: hash of the natural key columns (dbt_utils package).
    -- Caveat worth knowing: a surrogate key can't CREATE uniqueness —
    -- OTTO contains ~0.16% genuinely duplicated tracking events, so the
    -- unique test on this column is set to severity: warn, documenting
    -- the dirt instead of hiding it.
    {{ dbt_utils.generate_surrogate_key(
        ['session_id', 'event.aid', 'event.ts', 'event.type']
    ) }}                                   as event_id,

    session_id,
    event.aid                              as article_id,
    epoch_ms(cast(event.ts as bigint))     as occurred_at,
    event.type                             as event_type
from flattened

-- TIME-TRAVEL SWITCH for the incremental/snapshot exercises: the dataset
-- is a static snapshot, so we simulate "today" with a var. The default
-- (year 2100) lets everything through; pass e.g.
--   dbt build --vars '{simulate_now: 2022-08-14}'
-- to pretend only the first two weeks have arrived so far.
where occurred_at <= timestamp '{{ var("simulate_now", "2100-01-01") }}'
