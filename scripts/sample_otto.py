#!/usr/bin/env python3
"""Sample sessions from the OTTO recsys dataset.

The full train.jsonl has ~12.9M sessions / 216M events (~11 GB). For fast
dbt iteration we work on a reproducible random sample of sessions
(sampling whole sessions, never individual events, so session-level
metrics stay meaningful).

Reads straight from the Kaggle download - no need to extract 11 GB first:

    # from the Kaggle zip (contains train.jsonl / test.jsonl):
    python scripts/sample_otto.py --input data/raw/archive.zip

    # or from an extracted / gzipped file:
    python scripts/sample_otto.py --input data/raw/train.jsonl

Options:
    --sessions N    number of sessions to keep (default 200000)
    --head          take the first N sessions instead of a random
                    reservoir sample (much faster: stops reading early)
    --seed S        RNG seed for the reservoir sample (default 42)
    --output PATH   default data/sample/otto_sample.jsonl
"""

import argparse
import gzip
import io
import random
import sys
import zipfile
from pathlib import Path


def open_jsonl(path: Path):
    """Yield lines from a .jsonl, .jsonl.gz, or a .zip containing train.jsonl."""
    if path.suffix == ".zip":
        zf = zipfile.ZipFile(path)
        names = [n for n in zf.namelist() if n.endswith(".jsonl")]
        train = next((n for n in names if "train" in n), None)
        if train is None:
            sys.exit(f"No train*.jsonl found in {path}. Members: {names}")
        print(f"Reading {train} from {path.name} ...")
        return io.TextIOWrapper(zf.open(train), encoding="utf-8")
    if path.suffix == ".gz":
        return gzip.open(path, "rt", encoding="utf-8")
    return open(path, "r", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--input", required=True, type=Path)
    ap.add_argument("--output", type=Path, default=Path("data/sample/otto_sample.jsonl"))
    ap.add_argument("--sessions", type=int, default=200_000)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--head", action="store_true")
    args = ap.parse_args()

    args.output.parent.mkdir(parents=True, exist_ok=True)
    rng = random.Random(args.seed)
    kept: list[str] = []
    n_seen = 0

    with open_jsonl(args.input) as fh:
        for line in fh:
            if not line.strip():
                continue
            n_seen += 1
            if len(kept) < args.sessions:
                kept.append(line)
                if args.head and len(kept) == args.sessions:
                    break
            elif not args.head:
                # reservoir sampling: every session seen so far had an
                # equal chance of ending up in the sample
                j = rng.randrange(n_seen)
                if j < args.sessions:
                    kept[j] = line
            if n_seen % 1_000_000 == 0:
                print(f"  scanned {n_seen:,} sessions ...")

    with open(args.output, "w", encoding="utf-8") as out:
        out.writelines(kept)

    print(f"Wrote {len(kept):,} sessions (of {n_seen:,} scanned) -> {args.output}")


if __name__ == "__main__":
    main()
