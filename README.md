# otto-recsys-dbt

A step-by-step dbt learning project on the [OTTO recsys dataset](https://github.com/otto-de/recsys-dataset)
(12.9M real e-commerce sessions, 220M click/cart/order events, CC-BY 4.0),
modeled locally with **DuckDB**. Goal: build a recommendation-analytics
warehouse while covering every core dbt feature deeply enough for a
full-fledged dbt interview. A pricing phase is planned once the recsys
core stands.

## How we work

The project grows in phases, one dbt concept cluster per phase. Each phase
lands as a git commit — review the diff in IntelliJ's Git tool window,
ask questions, approve, and the next phase begins. Nothing is merged
without your review.

## Setup (one time)

```bash
# 1. create the conda environment
conda env create -f environment.yml
conda activate otto-recsys-dbt

# 2. download the OTTO dataset from Kaggle (browser is fine):
#    https://www.kaggle.com/datasets/otto/recsys-dataset
#    put the zip in data/raw/  (no need to extract it)

# 3. sample it down to a fast working set (~200k sessions)
python scripts/sample_otto.py --input data/raw/archive.zip

# 4. check the plumbing, then build
dbt debug
dbt build
```

Everything dbt builds lands in `data/otto.duckdb` (gitignored). To run
against the tiny checked-in fixture instead of the sample:

```bash
dbt build --vars '{otto_events_path: data/fixtures/otto_fixture.jsonl}'
```

## Project layout

```
models/staging/otto/   1:1 with the raw source — rename, retype, unnest. Views.
models/intermediate/   reusable building blocks (int_*). Ephemeral.
models/marts/core/     dim_articles (contract-enforced), fct_sessions. Tables.
models/marts/recs/     rec_covisitation — top-20 "also viewed/bought" per article.
models/marts/pricing/  price catalog (tiers seed + hash) and daily revenue.
scripts/               data acquisition & sampling, slim-CI runner
ci/                    reference GitHub Actions workflow (.example)
data/                  raw + sampled data and the DuckDB file (gitignored)
seeds/ tests/ macros/  filled in by later phases
analyses/ snapshots/
```

## Curriculum

| Phase | Builds | dbt features covered |
|-------|--------|----------------------|
| 0 ✅ | project skeleton, profiles, fixture | `dbt_project.yml`, profiles/targets, `dbt debug`, project structure conventions |
| 1 ✅ | raw source → `stg_otto__events` | sources, `external_location` (dbt-duckdb), staging conventions, `ref`/`source`, view vs table materializations, `vars` |
| 2 ✅ | data quality + docs | generic tests (`unique`, `not_null`, `accepted_values`) on models AND sources, singular tests, test severity, `dbt docs generate/serve`, doc blocks, source freshness (`relationships` tests arrive with the marts in phase 3) |
| 3 ✅ | core marts: `dim_articles`, `fct_sessions`, `rec_covisitation` | ref DAG, intermediate layer, ephemeral materialization, model contracts, `relationships` tests, grain thinking |
| 4 ✅ | incremental `fct_events` + article history | incremental models (`is_incremental()`, `{{ "{{ this }}" }}`, append vs delete+insert vs merge, `on_schema_change`, `--full-refresh`), snapshots (SCD-2, check vs timestamp strategy, dbt >=1.9 YAML syntax), test `where` config |
| 5 ✅ | reusable logic | packages (`dbt deps`, dbt_utils, surrogate keys), custom macros, Jinja loops + whitespace control, `execute` guard, `run_query`, hooks (`on-run-end` audit table, model `post_hook` index), `dbt run-operation` |
| 6 ✅ | pricing layer + consumption | seeds (`dbt seed`, column_types, when NOT to use them), range joins to seeds, deterministic synthetic data via hash(), exposures (lineage beyond dbt), analyses (`dbt compile`) |
| 7 ✅ | CI + interview drill | node selection syntax (`+`, `@`, `path:`, `tag:`), slim CI (`state:modified+`, `--defer`, `--favor-state`), `--empty`, dbt artifacts (`manifest.json`, `run_results.json`), GitHub Actions workflow, **[INTERVIEW.md](INTERVIEW.md)** drill sheet |

Each phase's commit message lists exactly which concepts it introduces.

**[INTERVIEW.md](INTERVIEW.md)** is the drill sheet: ~50 questions across
all ten topic areas, every one answerable from code in this repo.

### Phase 7 commands to try

```bash
./scripts/ci_check.sh           # slim CI locally: run once (full build),
                                # edit a model, run again -> only that
                                # model + descendants rebuild
dbt ls --select +rec_covisitation      # what it depends on
dbt ls --select dim_articles+          # what depends on it
dbt ls --select @fct_events            # ancestors + all their descendants
dbt run --select fct_daily_revenue --empty   # structure-only smoke test
# then read INTERVIEW.md with the repo open beside it
```

### Phase 6 commands to try

```bash
dbt seed                        # load seeds/price_tiers.csv
dbt build                       # seeds participate in build + DAG order
dbt compile --select revenue_by_price_tier
cat target/compiled/otto_recsys/analyses/revenue_by_price_tier.sql
dbt ls --select +exposure:pricing_revenue_dashboard   # dashboard's full upstream
# try: edit a tier's prices in the CSV, dbt build, watch revenue shift
```

### Phase 5 commands to try

```bash
dbt deps                            # install packages from packages.yml
                                    # (commit the generated package-lock.yml)
dbt build                           # note the audit hook line at the end
dbt run-operation warehouse_stats   # admin macro: row counts of every relation
# select * from meta.dbt_run_audit order by finished_at desc limit 20;
```

### Phase 4 exercise: simulated daily loads

The dataset is static, so `simulate_now` fakes the passage of time.
Start from scratch to see incremental + snapshot behavior end to end:

```bash
rm -f data/otto.duckdb

# "It's Aug 14" — first build: fct_events builds fully, snapshot takes v1
dbt build --vars '{simulate_now: 2022-08-14}'

# "A week passed" — fct_events INSERTS only the new week (watch the row
# counts + timing in the log); snapshot closes changed article rows and
# opens new versions
dbt build --vars '{simulate_now: 2022-08-21}'

# catch up to all data
dbt build

# inspect the SCD-2 history (articles with >1 version):
# select * from main_snapshots.snap_articles where dbt_valid_to is not null limit 20;

# wipe & rebuild the incremental table when logic changes:
dbt run --select fct_events --full-refresh
```

### Phase 2 commands to try

```bash
dbt test                        # run all tests (8: 5 model, 2 source, 1 singular)
dbt test --select stg_otto__events        # only this model's tests
dbt build                       # run + test in DAG order (models before their tests)
dbt docs generate && dbt docs serve       # browse lineage graph + column docs
dbt source freshness            # ERRORS on purpose — static 2022 snapshot breaches the SLA
```

## Dataset

OTTO events are `{aid, ts, type}` — article id, millisecond timestamp,
and one of `clicks` / `carts` / `orders`. There are no prices in the raw
data, which is why the pricing phase (6) introduces a seeded price
catalog. Sampling keeps whole sessions (never splits them), so
session-level metrics stay valid; use `--head` in the sampler for a fast
non-random cut, or the default seeded reservoir sample for an unbiased one.
