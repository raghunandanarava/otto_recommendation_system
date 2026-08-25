#!/usr/bin/env bash
# Slim CI, runnable locally.
#
# The idea behind "slim CI": on a pull request, don't rebuild the whole
# warehouse — build only what CHANGED and what depends on it, and read
# everything else from the production tables. Two flags do the work:
#
#   --state <dir>   compare against a previous run's manifest.json
#                   ("what does this branch change vs production?")
#   --defer         for models NOT selected, resolve ref() to the
#                   production relation instead of building a copy
#
# state:modified+ = the modified nodes AND their downstream dependents
# (the "+" suffix). Upstream models are deferred, not rebuilt.
#
# In real CI, PROD_MANIFEST_DIR is downloaded from the last successful
# main-branch run (S3, artifact storage, dbt Cloud). Here we simulate it
# with a local folder.

set -euo pipefail

PROD_MANIFEST_DIR="${PROD_MANIFEST_DIR:-ci_state}"

echo "==> dbt deps"
dbt deps

echo "==> parse project (catches Jinja/YAML/compile errors fast)"
dbt parse

if [[ -f "${PROD_MANIFEST_DIR}/manifest.json" ]]; then
    echo "==> slim run: only modified nodes + descendants, deferring the rest"
    dbt build \
        --select state:modified+ \
        --state "${PROD_MANIFEST_DIR}" \
        --defer \
        --favor-state
else
    echo "==> no baseline manifest found -> full build (this is what the"
    echo "    very first main-branch run does; it PRODUCES the baseline)"
    dbt build
fi

echo "==> publish this run's manifest as the new baseline"
mkdir -p "${PROD_MANIFEST_DIR}"
cp target/manifest.json "${PROD_MANIFEST_DIR}/manifest.json"

echo "==> done. Try it: edit a model, re-run, and watch how few nodes build."
