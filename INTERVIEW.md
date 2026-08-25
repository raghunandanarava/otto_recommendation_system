# dbt interview drill

Every question below is answerable from code in **this** repo. That's the
point: rehearse by opening the file, not by reciting a definition. When an
answer names a file, go read it before moving on.

---

## 1. Project anatomy

**Q: `dbt_project.yml` vs `profiles.yml` — why two files?**
`dbt_project.yml` describes the *project*: model paths, materializations,
vars, hooks. It's committed and shared. `profiles.yml` describes the
*connection*: warehouse type, credentials, target. It's per-developer and
normally lives in `~/.dbt/` (here it sits in the project root, which dbt
also checks, because the DuckDB "connection" is just a file path with no
secrets). One project, many profiles — that's how the same code runs
against your dev schema and against production.

**Q: What's a target?**
A named output inside a profile (`dev`, `ci`, `prod`), selected with
`--target`. Same code, different database/schema/credentials. `{{ target.name }}`
is available in Jinja, which is how people write "only sample data in dev"
logic.

**Q: Walk me through your project's layers.**
`sources` (raw JSONL, declared in `_otto__sources.yml`) → `staging`
(`stg_otto__events`: rename, retype, unnest — one model per source table,
materialized as views) → `intermediate` (`int_events__sequenced`: reusable
logic, ephemeral) → `marts` (`core`, `recs`, `pricing`: business entities,
materialized as tables). Layer boundaries are enforced by folder-level
configs in `dbt_project.yml`, not by convention alone.

**Q: Why is staging a view and marts tables?**
Staging does cheap transformations that don't benefit from being stored;
views cost nothing to rebuild and are never stale. Marts are expensive
aggregations queried repeatedly by BI, so paying the compute once at
build time and storing the result is the right trade.

---

## 2. Sources, refs, and the DAG

**Q: `ref()` vs `source()`?**
`source()` points at raw data dbt did *not* create. `ref()` points at
another dbt node. Both do two jobs: resolve to the correct schema for
the current target, and register a DAG edge so dbt knows the build order.
That's why you never hardcode a table name.

**Q: What does `ref()` accept as a target?**
Models, seeds, snapshots — node type is irrelevant. In this repo
`dim_article_prices` refs a *seed* (`price_tiers`) and a *model*
(`dim_articles`) in the same query, and a `relationships` test targets
the seed.

**Q: How does dbt decide build order?**
It parses `ref()`/`source()` calls to construct a DAG, then executes in
topological order across `threads` workers. There is no manual ordering.

**Q: Your source reads a file on disk — how?**
dbt-duckdb's `external_location` meta property. The source resolves to
`read_json_auto(...)` instead of a warehouse table, so DuckDB reads the
JSONL lazily at query time. No load step. (Adapter-specific — the general
lesson is that sources describe *where raw data lives*, and adapters differ.)

---

## 3. Materializations

**Q: Name them and when you'd use each.**

| Materialization | Behavior | Use when |
|---|---|---|
| `view` | recreated as a view each run | cheap transforms, always-fresh, staging |
| `table` | dropped & rebuilt each run | expensive logic queried often |
| `incremental` | first run builds, later runs process only new rows | big append-only fact tables |
| `ephemeral` | never built; inlined as a CTE into consumers | small reusable logic, no need to query directly |
| `materialized_view` | warehouse-managed auto-refreshing view | adapter-dependent; incremental-ish without dbt orchestration |

**Q: Downsides of ephemeral?** (`int_events__sequenced`)
Can't be queried, can't be tested directly, can't be selected on its own,
and its SQL is recomputed inside *every* consumer. Deep ephemeral chains
produce compiled SQL nobody can debug. Use it thin.

---

## 4. Incremental models — the big one

**Q: Walk me through `fct_events`.**
Config sets `materialized='incremental'`. The body is a normal select.
The `{% if is_incremental() %}` block adds
`where occurred_at > (select max(occurred_at) from {{ this }})`. On the
first run (table doesn't exist) or with `--full-refresh`, that block is
skipped and everything builds. On later runs only newer rows are scanned.

**Q: What is `{{ this }}`?**
The relation dbt is currently building — the already-existing table, which
is what makes "what do I already have?" answerable.

**Q: Strategies?**
- `append` — insert new rows. Fastest; duplicates if you re-process a window.
- `delete+insert` — delete rows matching the batch's `unique_key`, then insert. Handles restatements.
- `merge` — upsert on `unique_key` where supported (Snowflake, BigQuery, Databricks).
- `insert_overwrite` — replace whole partitions; the standard BigQuery/Spark pattern.

This project uses `append` because OTTO events are immutable facts, and
the max-timestamp filter is what keeps it safe.

**Q: When do you `--full-refresh`?**
When the model's *logic* changed (new column, changed calculation) — the
incremental branch only ever adds new rows, so old rows keep the old
logic until you rebuild. Also after fixing an upstream data bug.

**Q: `on_schema_change`?**
What to do when the model's columns change: `ignore`, `fail`,
`append_new_columns` (used here), `sync_all_columns`.

**Q: The late-arriving-data trap.**
A strict `> max(timestamp)` filter silently drops records that arrive
late. Real pipelines use a lookback window
(`> max(ts) - interval 3 days`) plus `delete+insert` on a unique key, so
reprocessing corrects rather than duplicates. Say this unprompted — it
shows production scars.

---

## 5. Tests

**Q: Generic vs singular?**
Generic: parameterized, declared in YAML, reusable
(`unique`, `not_null`, `accepted_values`, `relationships`, plus
package/custom ones). Singular: a `.sql` file in `tests/` — any query;
**it fails if it returns rows**. See
`tests/assert_event_timestamps_in_valid_range.sql`.

**Q: How do you write a custom generic test?**
A macro named `test_<name>` (or a file in `tests/generic/`) taking
`model` and `column_name`, returning failing rows. Then reference it in
YAML like any built-in.

**Q: A test fails but the data is knowingly imperfect. Options?**
`severity: warn` (report, don't fail), `error_if`/`warn_if` thresholds
(e.g. `error_if: ">1000"`), or a `where` config to scope the test to a
subset. This repo does two of the three: `event_id`'s unique test warns
because OTTO genuinely contains ~0.16% duplicate tracking events, and
`fct_events`' `not_null` test is scoped with `where`.

**Q: Where would you put a test — source or model?**
Both, for different reasons. Source tests catch upstream contract breaks
before you waste compute modeling garbage. Model tests protect your own
logic. This repo tests `session` uniqueness on the *source*.

**Q: `dbt test` vs `dbt build`?**
`dbt test` runs tests only. `dbt build` interleaves everything —
seeds, models, snapshots, tests — in DAG order, so a model's tests run
right after it builds and *its dependents are skipped if they fail*.
That last part is the real argument for `build`.

---

## 6. Snapshots

**Q: What problem do they solve?**
Source systems mutate rows in place; when the value changes, the old one
is gone. Snapshots capture change over time as **SCD Type 2**: dbt closes
the old version (`dbt_valid_to`) and inserts a new one (`dbt_valid_from`),
so history is queryable.

**Q: Strategies?**
`timestamp` — trust an `updated_at` column; cheap and precise, needs a
trustworthy column. `check` — compare the listed `check_cols` values
between runs; works anywhere but only detects changes at snapshot time.
`snap_articles` uses `check` because the derived dimension has no
`updated_at`.

**Q: What can snapshots *not* recover?**
Anything that changed between two snapshot runs. If a value flips twice
in a day and you snapshot daily, you record one change. Snapshot frequency
is the resolution limit of your history.

**Q: Where do snapshots live?**
Their own schema/database, never dropped and rebuilt. Losing a snapshot
table means losing history permanently — treat them as precious state.
(Syntax: dbt ≥1.9 defines them in YAML, as here; older projects use
`{% snapshot %}` blocks in `.sql` files. Know both.)

---

## 7. Jinja, macros, packages

**Q: Show me a macro you wrote and why.**
`macros/event_weight.sql` — the click/cart/order funnel weights used by
`rec_covisitation`. Before it, the weights were inline; once a second
model needed them, one definition beat two copies.

**Q: What is `execute` and why does it matter?**
dbt processes the project twice: a **parse** pass (`execute == false`)
that builds the DAG without a warehouse connection, and a **run** pass
(`execute == true`). Any macro that calls `run_query()` or touches the
database must guard on `execute`, or it explodes at parse time. See
`log_dbt_run.sql` and `warehouse_stats.sql`.

**Q: `dbt run-operation`?**
Invokes a macro straight from the CLI — no model involved. The standard
home for admin tasks: grants, cleanups, backfills, one-off DDL.
`dbt run-operation warehouse_stats` here.

**Q: Hooks?**
`on-run-start` / `on-run-end` fire per invocation (this project appends
run results to `meta.dbt_run_audit`). `pre_hook` / `post_hook` fire per
model — `rec_covisitation` creates its serving index in a `post_hook`.
Typical real uses: grants, vacuum/analyze, audit logging.

**Q: How do packages work?**
`packages.yml` + `dbt deps` installs into `dbt_packages/`. A package is
just a dbt project, so its macros and models become yours. Commit
`package-lock.yml` to pin exact versions. dbt_utils is near-universal;
`generate_surrogate_key` is used here.

**Q: Does a surrogate key guarantee uniqueness?**
No — and this repo is the proof. It hashes the natural key; if the source
has true duplicates, the hash duplicates too. It gives you a single
convenient join key, not a data-quality guarantee.

---

## 8. Seeds, sources, exposures, analyses

**Q: When is a seed the right answer — and when is it a trap?**
Right: small, static-ish, human-maintained reference data — mappings,
tier definitions, country codes, exclusion lists. `price_tiers.csv` is 5
rows of pricing *strategy*, reviewable as a git diff. Trap: loading
actual datasets as seeds. Seeds are parsed and INSERTed row by row;
they're not a data-loading tool. This project's 174MB of events come
through a *source*, not a seed.

**Q: What's an exposure for?**
Declaring what consumes dbt output — dashboards, ML jobs, apps — so
lineage doesn't end at the last model. It makes
`dbt ls --select +exposure:pricing_revenue_dashboard` answer "what does
this dashboard depend on?", and tells you who to warn before a breaking
change.

**Q: Analyses?**
`.sql` files that get compiled (`ref()` resolved) but never executed or
materialized. Version-controlled ad-hoc SQL. See
`analyses/revenue_by_price_tier.sql`.

**Q: Source freshness?**
`loaded_at_field` + `warn_after`/`error_after` thresholds; `dbt source
freshness` checks how stale the newest record is and is usually the
first alarm that an *upstream* pipeline broke. Ours errors deliberately
— the dataset is a frozen 2022 snapshot.

---

## 9. Node selection & CI

**Q: Selection syntax?**

```bash
dbt build --select my_model          # just it
dbt build --select +my_model         # it and everything upstream
dbt build --select my_model+         # it and everything downstream
dbt build --select +my_model+        # both directions
dbt build --select 2+my_model        # 2 generations upstream only
dbt build --select @my_model         # it, its ancestors, AND all their descendants
dbt build --select path:models/marts/pricing
dbt build --select tag:nightly
dbt build --select marts.core.*      # by fqn
dbt build --exclude rec_covisitation # everything but
dbt build --select "stg+ tag:daily"  # space = union, comma = intersection
```

**Q: What is slim CI?**
On a PR, build only what changed and what depends on it, and read
everything else from production. `--select state:modified+` finds the
changed nodes plus descendants by diffing against a baseline
`manifest.json` (`--state <dir>`); `--defer` makes `ref()` on
*unselected* models resolve to the production relation instead of
building a copy. `scripts/ci_check.sh` runs it locally: this project
goes from 44 nodes / ~100s to 4 nodes / 0.7s after a one-model edit.

**Q: `--defer` and `--favor-state`?**
`--defer` resolves unselected refs to the other environment. By default
dbt still prefers a relation that exists in *your* target;
`--favor-state` forces it to use the deferred (production) one, which is
what you want in CI where your schema may hold stale leftovers.

**Q: What artifacts does dbt produce?**
`target/manifest.json` — the complete project graph (nodes, columns,
tests, lineage); the state baseline, and what powers dbt docs.
`run_results.json` — per-node status and timing; feed it to monitoring
to catch models that are quietly getting slower. `catalog.json` — the
warehouse metadata that `dbt docs generate` collects.

**Q: `--empty`?**
Builds every selected model with `limit 0` — real DDL, no data. A fast
structural smoke test that a PR's SQL is valid against the real warehouse
without paying for a full build. Here: 0.17s.

(The reference GitHub Actions workflow is `ci/dbt_ci.yml.example` — move
it to `.github/workflows/` to make it live.)

**Q: What would you run in CI beyond `dbt build`?**
`dbt parse` first (catches Jinja/YAML errors in seconds), SQLFluff or
`dbt sqlfmt` for linting, `dbt source freshness` on a schedule rather
than per-PR, and a check that `dbt docs generate` succeeds.

---

## 10. Questions about *this* project

**Q: What's the grain of each mart?**
`dim_articles` — article. `fct_sessions` — session. `fct_events` — event.
`rec_covisitation` — (article, co_article) pair. `dim_article_prices` —
article. `fct_daily_revenue` — date. Stating grain unprompted is the
single fastest way to sound like someone who has built marts before.

**Q: How does the recommender work?**
Session co-visitation. Self-join events within a session, weight each
co-occurrence by the partner event type (click 1, cart 3, order 6),
aggregate per (article, co_article), rank, keep top 20. Bounded to each
session's 30 most recent events, because pair count grows quadratically
with session length. This counting approach is essentially what topped
OTTO's own Kaggle leaderboard — the model that beats it is usually not
worth the operational cost.

**Q: Prices are synthetic. Doesn't that invalidate the pricing layer?**
The *values* are synthetic; the *modeling* is real. Prices derive
deterministically (`hash(article_id)` inside a tier range) so every
rebuild is reproducible, and the tier boundaries live in a seed, so
re-pricing the catalog is a reviewable one-line diff. Swapping in a real
catalog means changing one model, not the layer.

**Q: What would you do differently at production scale?**
Partition `fct_events` by date and switch to `insert_overwrite`; add a
lookback window for late data; make `rec_covisitation` incremental over
a rolling window instead of a full rebuild; move duplicate-event handling
upstream instead of tolerating it with a warn; add freshness monitoring
on real sources; wire `run_results.json` into alerting.

**Q: What's the weakest part of this project?**
Good interviewers ask. Honest answer: the co-visitation model rebuilds
6.5M rows from scratch every run, which won't hold at full 220M-event
scale — it should be windowed and incremental. And `dim_articles`
re-scans staging rather than reading `fct_events`, so the event data is
effectively scanned twice per build.

---

## Rapid-fire

- **`dbt run` vs `dbt build`** — build = seeds + models + snapshots + tests in DAG order, with dependents skipped on failure.
- **`dbt compile`** — render Jinja to SQL in `target/compiled/` without executing. Your best debugging tool.
- **`dbt debug`** — verify config and warehouse connection.
- **`dbt ls`** — list nodes matching a selector; test a selector before running it.
- **`dbt clean`** — delete `target/` and `dbt_packages/`.
- **Where does a model's schema come from?** `generate_schema_name` macro; override it to change the dev/prod schema convention.
- **Two models, same name?** Compilation error. Model names are globally unique.
- **Can a model be materialized differently per environment?** Yes — `{{ 'view' if target.name == 'dev' else 'table' }}`.
- **What's a contract?** `contract: {enforced: true}` + declared `data_type`s; dbt verifies the built relation matches, failing the build instead of silently changing a downstream consumer's schema. On `dim_articles` here.
