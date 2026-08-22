-- INCREMENTAL event fact. Grain: event.
--
-- A table is rebuilt from scratch every run; an INCREMENTAL model keeps
-- its existing rows and only processes what's new — essential once a
-- source is billions of rows. First run (or --full-refresh) builds the
-- whole table; every later run enters the is_incremental() branch.
--
-- Strategy notes (interview gold):
--   append        : just insert the new rows. Fastest, but re-processing
--                   an old window silently duplicates — our max-timestamp
--                   filter is what protects us.
--   delete+insert : delete rows matching the new batch's unique_key,
--                   then insert. Handles late corrections.
--   merge         : upsert by unique_key where the warehouse supports it.
-- We use append because OTTO events are immutable facts.

{{
    config(
        materialized='incremental',
        incremental_strategy='append',
        on_schema_change='append_new_columns'
    )
}}

select
    session_id,
    article_id,
    occurred_at,
    cast(occurred_at as date)   as event_date,
    event_type

from {{ ref('stg_otto__events') }}

{% if is_incremental() %}
-- {{ this }} = the already-built table in the warehouse. Only rows newer
-- than what we already have get scanned in.
where occurred_at > (select coalesce(max(occurred_at), timestamp '1970-01-01') from {{ this }})
{% endif %}
