# 11-28 批次

本批两件事，都是为了把检测器两张表的口径补齐：

1. **5 条 minimal blocking 搬到 Linux 上复核**——确认 Windows 上的 `5/5` 不是平台假象；
2. **`boltdb#341` 补跑 `-race`**——它是唯一"已复现、但从未跑过检测器"的上游 non-blocking 案例。

虚拟机：`ubuntu1804-p4`，Ubuntu 18.04.6 / kernel 4.15.0-213 / **4 核**；工具链 `/usr/local/go`（1.27.3）与 `/usr/local/go1.10.8`。

---

## 1. 5 条 minimal blocking 的 Linux 复核

`cockroachdb-1cc69980`、`etcd#6873`、`etcd double-lock`、`kubernetes#62464`、`kubernetes#20697`，
每条 10 轮，共 **50 次**，go1.27.3。

| 结果 | 说明 |
|---|---|
| **50 / 50 全部** `all goroutines are asleep - deadlock!` | 与 Windows（go1.26.8）10/10 一致 |

**结论**：这 5 条是**确定性自锁**（裸进程、无 timer、无 IO goroutine，`checkdead()` 条件必被满足），
Table 8 维持 `6 / 11`（上游 1/6 + minimal 5/5）不变；minimal 的 5/5 只证明"最小复现体确实会自锁"。

**附带发现**：`/usr/local/go1.10.8` **无法构建这 5 条**（它们带 `go.mod`、用模块路径互相 import，
go1.10 报 `cannot find package ...`）。所以"对齐 2018 工具链语义"在 minimal 体上做不到，
这条要作为 threats to validity 写明。

产物：`ALL/11-28/minimal-blocking/`（`run_all.sh`、`results.csv` 50 行、`summary.txt`、`env.txt`、`logs/`、`README.md`）。

> **仓库内能看到什么**：`ALL/` 是本地归档、不进 git（见 §4），所以上面这 50 轮的原始日志**不在克隆里**。
> 克隆里可核的是同一批 5 条在 Windows（go1.26.8）上的 10 轮日志，位于各 case 目录
> （`code/cases/blocking/{cockroachdb-1cc69980,etcd-6873-double-lock,kubernetes-62464-20697}/`）；
> Linux 复核的结论是"Table 8 维持 6/11 不变"，因此不影响任何进表的数字。

---

## 2. `boltdb#341` 的 `-race` 补测

buggy `55af28c` vs fixed `c69cb102`，go1.10.8。三套探针 × 两侧 × 3 轮 = **18 次运行**：

| 探针 | buggy | fixed |
|---|---|---|
| A 原样（不 Commit） | `VERDICT=BUG close_returned_early closeMs=0` ×3 | `close_waited closeMs=160` ×3 |
| B 并发 Put + Close | `puts≈97–100 万`，不崩 ×3 | `puts≈109–136 万` ×3 |
| C Close 后继续 Commit | **SIGSEGV ×3** | `COMMIT_OK` + `CLOSE_DONE` ×3 |

**0 条 `WARNING: DATA RACE`。**

- **探针 B 是必要的反例**：bolt 的 `Put` 只写事务内存里的 node，`Commit` 才落 mmap，
  所以"并发"不等于"触雷"；
- **探针 C 才是真路径**：崩溃栈 `Tx.Commit → Bucket.spill → Cursor.search → Bucket.pageNode`
  （`bucket.go:692`，读已被 `Close` munmap 的页）；
- **`-race` 看不见它**：对象生命周期问题，`munmap` 不在 TSan 插桩范围，且崩溃早于报告。

产物：`code/cases/non-blocking/boltdb-341/logs/vm-1128/`（`SUMMARY.md`、两份 CSV、18 个日志）、
`code/cases/non-blocking/boltdb-341/scripts/`。清单表已更新为 `runs=9, detected=0, status=done`。

---

## 3. 对两张表的影响

| 表 | 旧 | 新 | 上游口径 |
|---|---|---|---|
| Table 8（死锁） | 6/11（上游 1/6） | 不变 | **1 / 6** |
| Table 12（`-race`） | 3/6，后改 5/8 | **5/9** | **1 / 4** |

**口径纪律**：

- 主数字只描述**我们自己的案例集**，跨研究可比只看上游子集（`1/6`、`1/4`）；
- `5/9 ≈ 56%` 与论文 `10/20 = 50%` 数字接近纯属巧合——我们 9 条里 5 条是 minimal，论文 20 条全是上游程序；
- `1/4` 的分母只有 4，任何一条都能左右 25 个百分点，因此**只报计数，不报百分比**。

---

## 4. 目录说明

按 `docs/PLACEMENT.md` 的约定，本批产物全部归到 **`ALL/11-28/`**（与 `ALL/11-14`、`11-18`、`11-21` 同级）：

```
ALL/11-28/
├── README.md              批次索引（产物清单 + 复跑入口）
├── minimal-blocking/      5 条 minimal blocking 的 Linux 复核
│   ├── run_all.sh  results.csv  summary.txt  env.txt  logs/  README.md
├── etcd-4474/             4474 的崩溃复现（证明它不是死锁）
│   ├── run_4474.sh  4474.csv  logs/  README.md
└── boltdb-341-race/       仅留汇总 CSV + 指针
    ├── boltdb341.csv  boltdb341C.csv  README.md
```

两条纪律：

1. **证据随 case 走**：`boltdb#341` 的 18 个运行日志与驱动脚本在
   `code/cases/non-blocking/boltdb-341/`（`logs/vm-1128/`、`scripts/`），`ALL/` 下只留汇总，避免一份证据两处。
2. **`ALL/` 是本地归档**，不进 git（根 `.gitignore` 第 97 行的 `ALL/` 已覆盖）；进仓库的是 `code/ data/ docs/ report/ results/` 五棵主树。
- 已入库的证据按仓库惯例放在**案例目录**下（`code/cases/.../logs/vm-1128/`），不依赖上面那个镜像。
