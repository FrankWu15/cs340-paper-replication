# CS340 研究论文复现 —— 仓库根入口
# Replication of "Understanding Real-World Concurrency Bugs in Go" (ASPLOS'19)
#
# 所有分析/部署目标都委托给 code/harness/run.sh（修正版），保证与直接调脚本一致；
# 这里不重复实现路径解析，只做薄封装 + case 分发。
#
# 路径全部可覆盖，不写死绝对路径：
#   make setup REPO_ROOT=/data/6app PYTHON=python3.11 GO_MODERN=/usr/local/go/bin/go

SHELL  := /usr/bin/env bash
RUN    := bash code/harness/run.sh
PYTHON ?=

.DEFAULT_GOAL := help
.PHONY: help setup setup-repos check-pins parse env-report goast mine static \
        compare static-all feasibility audit test doctor cases case extension clean

help:  ## 显示所有目标
	@echo "CS340 replication — targets:"
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | \
	  awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-14s\033[0m%s\n", $$1, $$2}'
	@echo ""
	@echo "示例: make setup && make check-pins"
	@echo "      make case CASE=blocking/grpc-793"
	@echo "      make cases            # 列出 33 个 case"

## ---------------------------------------------------------------- 环境与数据

setup: setup-repos check-pins  ## 一键部署：拉 6 个上游仓 + 校验 commit 对齐

setup-repos:  ## 克隆 6 个上游仓库并精确对齐论文 commit（约 430MB）
	$(RUN) setup-repos

check-pins:  ## 校验 6 仓是否停在 data/repo.lock.tsv 记录的 commit
	$(RUN) check-pins

parse:  ## 官方 artifact -> data/bug_table_*.csv、bugs_master.csv
	$(RUN) parse

env-report:  ## 环境快照 -> results/out/p0_env_report.md
	$(RUN) env-report

goast:  ## 编译 Go AST 统计器 -> bin/goast
	$(RUN) goast

test:  ## 冒烟测试：commit 对齐 + artifact 解析
	$(RUN) test

doctor:  ## 打印各分析脚本 --help，核对 CLI 参数
	$(RUN) doctor

## ---------------------------------------------------------------- 分析流水线

mine:  ## P1 关键词挖掘（6 个仓库）
	$(RUN) mine

static:  ## P2 静态原语统计（需先 make goast）
	$(RUN) static

compare:  ## P2 与论文 Table 2 / Table 4 逐格对照
	$(RUN) compare

static-all:  ## static + compare
	$(RUN) static-all

feasibility:  ## P4 前置：41 条目标 bug 可行性表
	$(RUN) feasibility

audit:  ## bug 表一致性审计（41 vs 44 口径、空白来源）
	$(RUN) audit

## ---------------------------------------------------------------- 单条复现

cases:  ## 列出全部 33 个 case 目录
	@echo "blocking (22 目录 / 24 条):"
	@for d in code/cases/blocking/*/; do echo "  blocking/$$(basename $$d)"; done
	@echo "non-blocking (11 目录 / 11 条):"
	@for d in code/cases/non-blocking/*/; do echo "  non-blocking/$$(basename $$d)"; done

case:  ## 跑单条 case：make case CASE=blocking/grpc-793
	@test -n "$(CASE)" || { echo "[x] 用法: make case CASE=blocking/grpc-793"; exit 1; }
	@d=code/cases/$(CASE); \
	if [ -f "$$d/run.sh" ]; then \
	  echo "[i] $$d/run.sh"; cd "$$d" && RUNS=$${RUNS:-3} bash run.sh; \
	elif [ -f "$$d/run_real.sh" ]; then \
	  echo "[i] $$d/run_real.sh（需连虚拟机）"; cd "$$d" && bash run_real.sh; \
	elif [ -f "$$d/scripts/run_experiments.sh" ]; then \
	  echo "[i] $$d/scripts/run_experiments.sh"; cd "$$d" && bash scripts/run_experiments.sh; \
	else \
	  echo "[x] $$d 下没有 run.sh / run_real.sh / scripts/run_experiments.sh"; exit 1; \
	fi

extension:  ## 扩展实验：GOMAXPROCS 扫描（5 个 bug、980 次运行）
	@for f in code/extension/*; do echo "  $$f"; done
	@echo "[i] 参数与结论见 code/extension/README.md"

clean:  ## 清理中间结果（保留 data/、各 case 的 logs/ 与 results/）
	rm -rf results/out
	@echo "[ok] 已清理 results/out"
