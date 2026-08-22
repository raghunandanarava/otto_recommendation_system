-- SINGULAR test: an arbitrary SQL query that FAILS if it returns any rows.
-- Use these for business assertions that generic tests can't express.
--
-- The OTTO dataset covers Aug 2022 (+/- a few days). Any event outside a
-- generous window means the ms-epoch conversion in staging broke (classic
-- bug: treating milliseconds as seconds shifts dates to 1970).

select
    session_id,
    article_id,
    occurred_at
from {{ ref('stg_otto__events') }}
where occurred_at not between timestamp '2022-07-01' and timestamp '2022-10-01'
