-- INTERMEDIATE layer (int_*): reusable building blocks between staging and
-- marts. This one is materialized as EPHEMERAL (see dbt_project.yml):
-- it never exists in the warehouse — dbt inlines it as a CTE into every
-- model that ref()s it.
--
-- Trade-off to know for interviews: ephemeral avoids clutter and always
-- reflects fresh upstream data, but its SQL is re-computed inside EACH
-- consumer, can't be tested or selected directly, and deep ephemeral
-- chains make compiled SQL unreadable. Use sparingly.

select
    session_id,
    article_id,
    occurred_at,
    event_type,

    -- position of the event within its session, first -> last ...
    row_number() over (
        partition by session_id order by occurred_at, article_id
    ) as event_seq,

    -- ... and last -> first, to grab "the most recent N events" cheaply
    row_number() over (
        partition by session_id order by occurred_at desc, article_id
    ) as event_seq_desc

from {{ ref('stg_otto__events') }}
