# Replication of "Understanding Real-World Concurrency Bugs in Go" (ASPLOS'19)
#
# Every target is delegated to run.sh so that behaviour is identical with and without make.
# On Linux / macOS / CI use make; on Windows call ./run.sh <target> directly.

SHELL := /usr/bin/env bash
RUN   := bash run.sh

.DEFAULT_GOAL := help
.PHONY: help setup-repos setup-artifact check-pins parse env-report goast mine static compare static-all feasibility audit test clean

help:            ## show all targets
	@$(RUN) help

setup-repos:     ## clone the 6 upstream repositories and pin them to the paper's commits
	@$(RUN) setup-repos

setup-artifact:  ## clone the official artifact (go-concurrency-bugs) that parse/audit/test need
	@$(RUN) setup-artifact

check-pins:      ## verify the repos sit on the commits recorded in repo.lock.tsv
	@$(RUN) check-pins

parse:           ## artifact -> data/*.csv
	@$(RUN) parse

env-report:      ## environment and snapshot summary -> results/out/p0_env_report.md
	@$(RUN) env-report

goast:           ## build the Go AST counter into $(BIN_DIR)
	@$(RUN) goast

mine:            ## P1 keyword mining (6 repositories)
	@$(RUN) mine

static:          ## P2 static primitive counting (6 repositories)
	@$(RUN) static

compare:         ## P2 cell-by-cell comparison against the paper's Table 2/4
	@$(RUN) compare

static-all: static compare ## static + compare

feasibility:     ## P4 prerequisite: feasibility table for the 41 target bugs
	@$(RUN) feasibility

audit:           ## bug table consistency audit
	@$(RUN) audit

test: check-pins parse ## smoke test: commit pins + artifact parsing
	@echo "[ok] smoke test passed"

clean:           ## remove generated reports and intermediate results (keeps data/ and logs/)
	@rm -f results/out/*.json results/out/commits_*.csv
	@echo "[ok] intermediate results under results/out removed"
