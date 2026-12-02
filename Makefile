# CS340 paper replication -- repository root entry point
# Replication of "Understanding Real-World Concurrency Bugs in Go" (ASPLOS'19)
#
# Every analysis/deployment target is delegated to code/harness/run.sh (the corrected version), so that running
# through make and calling the script directly behave identically; path resolution is not re-implemented here,
# this file is only a thin wrapper plus case dispatch.
#
# All paths can be overridden, no absolute paths are hard-wired:
#   make setup REPO_ROOT=/data/6app PYTHON=python3.11 GO_MODERN=/usr/local/go/bin/go

SHELL  := /usr/bin/env bash
RUN    := bash code/harness/run.sh
PYTHON ?=

.DEFAULT_GOAL := help
.PHONY: help setup setup-repos setup-artifact check-pins parse env-report goast mine static \
        compare static-all feasibility audit test doctor cases case extension clean

help:  ## show all targets
	@echo "CS340 replication — targets:"
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | \
	  awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-14s\033[0m%s\n", $$1, $$2}'
	@echo ""
	@echo "examples: make setup && make check-pins"
	@echo "          make case CASE=blocking/grpc-793"
	@echo "          make cases            # list the 33 case directories"

## ---------------------------------------------------------------- environment and data

setup: setup-repos setup-artifact check-pins  ## one-shot deployment: 6 upstream repos + official artifact + pin check

setup-repos:  ## clone the 6 upstream repositories and pin them to the paper's commits (about 430MB)
	$(RUN) setup-repos

setup-artifact:  ## clone the official artifact (go-concurrency-bugs) that parse/audit/test need
	$(RUN) setup-artifact

check-pins:  ## verify the 6 repos sit on the commits recorded in data/repo.lock.tsv
	$(RUN) check-pins

parse:  ## official artifact -> data/bug_table_*.csv, bugs_master.csv
	$(RUN) parse

env-report:  ## environment snapshot -> results/out/p0_env_report.md
	$(RUN) env-report

goast:  ## build the Go AST counter -> bin/goast
	$(RUN) goast

test:  ## smoke test: commit pins + artifact parsing
	$(RUN) test

doctor:  ## print each analysis script's --help and verify its CLI flags
	$(RUN) doctor

## ---------------------------------------------------------------- analysis pipeline

mine:  ## P1 keyword mining (6 repositories)
	$(RUN) mine

static:  ## P2 static primitive counting (needs make goast first)
	$(RUN) static

compare:  ## P2 cell-by-cell comparison against the paper's Table 2 / Table 4
	$(RUN) compare

static-all:  ## static + compare
	$(RUN) static-all

feasibility:  ## P4 prerequisite: feasibility table for the 41 target bugs
	$(RUN) feasibility

audit:  ## bug table consistency audit (41 vs 44 accounting, blank provenance)
	$(RUN) audit

## ---------------------------------------------------------------- single reproduction

cases:  ## list all 33 case directories
	@echo "blocking (22 directories / 24 items):"
	@for d in code/cases/blocking/*/; do echo "  blocking/$$(basename $$d)"; done
	@echo "non-blocking (11 directories / 11 items):"
	@for d in code/cases/non-blocking/*/; do echo "  non-blocking/$$(basename $$d)"; done

case:  ## run a single case: make case CASE=blocking/grpc-793
	@test -n "$(CASE)" || { echo "[x] usage: make case CASE=blocking/grpc-793"; exit 1; }
	@d=code/cases/$(CASE); \
	if [ -f "$$d/run.sh" ]; then \
	  echo "[i] $$d/run.sh"; cd "$$d" && RUNS=$${RUNS:-3} bash run.sh; \
	elif [ -f "$$d/run_real.sh" ]; then \
	  echo "[i] $$d/run_real.sh (needs the VM)"; cd "$$d" && bash run_real.sh; \
	elif [ -f "$$d/scripts/run_experiments.sh" ]; then \
	  echo "[i] $$d/scripts/run_experiments.sh"; cd "$$d" && bash scripts/run_experiments.sh; \
	else \
	  echo "[x] $$d has no run.sh / run_real.sh / scripts/run_experiments.sh"; exit 1; \
	fi

extension:  ## extension experiment: GOMAXPROCS sweep (5 bugs, 980 runs)
	@for f in code/extension/*; do echo "  $$f"; done
	@echo "[i] parameters and conclusions: code/extension/README.md"

clean:  ## remove intermediate results (keeps data/ and each case's logs/ and results/)
	rm -rf results/out
	@echo "[ok] results/out cleaned"
