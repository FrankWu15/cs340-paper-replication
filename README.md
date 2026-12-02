# CS340 研究论文复现 · 小组交付

## CS340 Research Paper Replication

澳门科技大学 CS340 课程论文复现项目（2026–2027 学年）
Macau University of Science and Technology, CS340 Research Paper Replication (AY 2026–2027)

复现论文：*Understanding Real-World Concurrency Bugs in Go*（Tu, Liu, Song, Zhang; ASPLOS'19）
数据集：<https://github.com/system-pclub/go-concurrency-bugs>

> **当前进度（2026-11-22）**　论文标记为「已复现」的 **41 条**目标中完成 **24 条（59%）**；
> blocking **17/21（81%）**、non-blocking **7/20（35%）**。论文 19 项实验里
> **9 张表可以直接交付、其中 6 张逐格与论文一致**；两个检测器实验（Table 8 / Table 12）
> 有实测，但分母比论文小。逐条清单见 [docs/REPRODUCTION-TABLE.md](docs/REPRODUCTION-TABLE.md)。

本仓库只有一套结构：四位成员的产出已合并为统一布局，**一条 bug 一个自包含目录，按 blocking /
non-blocking 分两类**（33 个目录、35 个 bug 点）。往哪个目录放文件见 [docs/PLACEMENT.md](docs/PLACEMENT.md)，
旧材料搬到哪去了见 [docs/MIGRATION.md](docs/MIGRATION.md)。

## 组员 / Team Members

| GitHub | 姓名 Name | 学号 Student ID |
|---|---|---|
| FrankWu15 | 吴德诚 Wu Decheng | 1240012684 |
| DreamingZhu111 | 朱奕铭 Zhu Yiming | 1240012557 |
| icecream1293 | 李振炜 Li Zhenwei | 1240012318 |
| Semliii | 许汝轩 Xu Ruxuan | 1240011357 |

## 复现论文 / Selected Paper

- **论文 / Title**: Understanding Real-World Concurrency Bugs in Go (ASPLOS 2019)
- **作者 / Authors**: Tengfei Tu, Xiaoyu Liu, Linhai Song, Yiying Zhang
- **论文链接 / Paper**: <https://songlh.github.io/paper/go-study.pdf>
- **官方代码 / Artifacts**: <https://github.com/system-pclub/go-concurrency-bugs>

## 时间节点 / Milestones

- 组队截止 Team formation: 2026-10-25
- 换论文截止 Paper change deadline: 2026-11-01
- 最终答辩 Final presentation: 2026-12-01
- 每周 commit 检查 Weekly TA check: 每周日 23:59 / Every Sunday 23:59

---

# 一、现在做到哪了

## 1.1 一句话

论文从 171 个 bug 中挑出 41 个做复现实验（blocking 21 + non-blocking 20），我们复现了其中 **24 个**，
并把「复现形态」分成两栏记录——**真实源码跑通 11 条，最小复现体 8 条，另有 5 条早期案件没有形态记录**。
这个分栏是刻意保留的，理由见第三节。

## 1.2 按应用

| 应用 | 论文目标 | 已复现 | 覆盖率 | 未做 |
|---|---:|---:|---:|---:|
| etcd | 13 | 6 | 46% | 7 |
| grpc-go | 10 | 7 | 70% | 3 |
| boltdb | 4 | 3 | 75% | 1 |
| docker | 8 | 5 | 63% | 3 |
| kubernetes | 4 | 2 | 50% | 2 |
| cockroachdb | 2 | 1 | 50% | 1 |
| **合计** | **41** | **24** | **59%** | **17** |

## 1.3 按类型

| 类型 | 论文目标 | 已复现 | 覆盖率 | 未做 |
|---|---:|---:|---:|---:|
| blocking | 21 | 17 | 81% | 4 |
| non-blocking | 20 | 7 | 35% | 13 |
| **合计** | **41** | **24** | **59%** | **17** |

差距几乎全在 non-blocking。原因有两条，都在文档里有据可查：

1. 竞争类 bug 依赖 `-race` 在特定 Go 版本组合上暴露，而本机 `go build -race` 的产物启动即
   `0xC0000139`（race 运行时 DLL 缺失），只能用「可观测不变量」替代取证；
2. non-blocking 的触发窗口比 blocking 窄，3 次采样经常抽不到，需要几十到上百轮。

## 1.4 仓库里的 bug 点比 24 多

仓库累计 **35 个 bug 点**，其中 24 条落在论文这 41 条内，另外 **11 条在集合外**
（`defdb743c`、`1cc69980`、etcd#6873、etcd double-lock、k8s#62464、#20697、etcd#4997、
grpc#1546、k8s#9926、docker `0d9e543`、Moby#16309）。集合外的**不计入分子**——这是口径问题，
不是谦虚：论文的 41 条是一个特定子集，把集合外的工作算进覆盖率就是虚报。

---

# 二、与原论文的逐项对照

论文一共 19 项实验活动。下面按「对得上 / 有差距 / 与论文不一致 / 没做」四类分开讲，
每一类的判定标准写在标题里。

## 2.1 对得上的（11 项实验 / 9 张表，可直接交付）

| # | 论文实验 | 论文产出 | 我们的结果 | 偏差 / 判定 |
|---:|---|---|---|---|
| 1 | 六个应用的元信息 | Table 1 | 逐仓库回溯到 commit 数与论文相等的切点 | **6/6 完全相等，0 误差** |
| 2 | goroutine 创建点 | Table 2 | `goast` 走 AST（非正则）统计六个仓库 | Total 列**平均绝对偏差 4.5%** |
| 3 | 二维分类 | Table 5 | 用 artifact 标签重算 | 与原表一致 |
| 4 | 并发原语用量 | Table 4 | 同上工具统计 Mutex / chan | **Mutex 合计 +1.8%、chan −8.1%** |
| 5 | blocking 致因分布 | Table 6 | artifact 两张 one-hot 表交叉统计 | **6×6 逐格一致，0 处差异** |
| 6 | blocking 修复策略 + lift | Table 7 | 同上 | 逐格一致；lift Mutex×Moves **1.52**、Chan×Adds **1.42** 与论文同值 |
| 7 | non-blocking 致因分布 | Table 9 | 同上 | **6×6 逐格一致** |
| 8 | non-blocking 修复策略 + lift | Table 10 / 11 | 同上 | 逐格一致；anon.×Data Private **2.23**、chan×Moves **2.21** 同值 |
| 9 | 原语比例时间演化 | Fig 2 / Fig 3 | 6 应用 × 14 季度 | 逐点偏差 **0.5–3.3 pp** |
| 10 | gRPC-C 与 gRPC-Go 对照 | §3.1、Table 4 | v1.11/v1.12 源码实测 | C 侧 **746 精确命中**（论文 746），Go 侧 771（−1.9%） |

这 10 行覆盖论文 19 项里的 11 项（Table 10 与 11、Fig 2 与 3 各算两项），
共同点是**只依赖源码与 artifact 标注，不依赖运行时**，所以能做得比较干净。
其中 Table 6/7/9/10/11 五张表是逐格 0 差异——脚本内置了论文参考字典，任何一格对不上就以非零码退出，
不是人工比对出来的「差不多」。

## 2.2 有差距的（4 项：方向对，分母小）

| 论文实验 | 论文 | 本文 | 差距性质 |
|---|---|---|---|
| Table 8 · 内置死锁检测器 | 21 个 blocking 中检出 **2** | 已测 11 条、检出 **6**；但能同口径比较的 real-repo 只有 6 条、检出 **1** | **分母不可比**：6 条检出里 5 条来自最小复现体 |
| Table 12 · `-race` 检出率 | 20 个 non-blocking 中检出 **10** | 已测 6 条，检出 **3** | 分母 6 vs 20；且 3 条新案没跑 `-race` |
| Fig 4 · bug 生命周期 | 171 条，全 6 应用 | 63 条，3/6 应用 | 规模缩小，形状对得上 |
| Table 3 · 动态创建点 | 并发 1000 → 201,460 线程（比值 201.46） | 1000 并发 → 1019 goroutine，÷201.46 = **5.06**（C 线程池 5 线程） | **比值列复现**；存活时间列口径不可对齐 |

**Table 8 为什么不能报 6/11。** 论文的 2/21 是「真实程序跑起来，Go 运行时自己抓到了死锁」。
我们已测的 11 条里，5 条是 minimal——它们报死锁只证明复现体自己会锁死，不能证明 Go 抓到了真实 bug。
能跟论文放在一起比的只有 real-repo 那一行：**1/6**。剩下 6 条 blocking 干脆没测检测器
（11-21 新增的 4 条里，`VERDICT: DEADLOCK` 是驱动侧 3~5 秒外部超时判的，日志里没有
`all goroutines are asleep`），所以既不进分子也不进分母。

**grpc 五条为什么全不报。** 死锁是成立的（SIGQUIT 栈可证），不报的原因已实测确认：
`checkdead()` 要求全体 goroutine 睡死且 timers 为空、netpoll 无事件，而真实 server 永远有
IO / select 协程活着。这是**检测器的设计边界**，不是我们没复现出来。

## 2.3 与论文不一致的地方（3 处，如实记录）

这三处不是我们做错了，是**按论文自己的数据复算时对不上**。写进报告比藏起来更安全，因为评委照着
论文表格一算就能发现。

**一、Table 7 的正文表述与其表格不自洽。** 论文正文称「其余组合均低于 1.16」，但按同一公式，
Chan×Changes = **1.63**，高于它报的 1.42 与 1.52。只有把「样本数 > 10」同时作用到 fix 侧
（Chan×Changes 的 fix 样本只有 9）时，排序才回到 1.52 / 1.42。论文没说明过滤作用在哪一维，
我们把两种口径都给出。

**二、`chan × Channel` 的 2.7 无法用 Table 11 复算。** 我们得到 3.11（差 15%）。要凑出 2.7 需要
`n(Channel) = 22` 或 `N ≈ 75`，推测论文 `P(B)` 数的是「补丁中出现 channel 的次数」而不是
「用了 channel 的 bug 数」。这条不硬凑。

**三、Table 4 的 `atomic` / `Once` 两列整体镜像。** 论文的 `atomic` 列与我们统计的 `sync.Once`
在 6/6 仓库吻合（Docker 15↔14、K8s 48↔45、etcd 13↔11、CRDB 16↔13、gRPC 9↔9、BoltDB 1↔1），
而它的 `Once` 列是我们的 5~10 倍。排版错位已排除（表头与数据列的 x 坐标逐一对齐），
只能是原作者统计脚本的归类与常规理解不同。没有原作者脚本，我们标注为**不可比**，不猜规则。

## 2.4 没做的（2 项）与只做了一半的（1 项）

（论文第 6 项「复现 bug」不在这张清单里，它是本文第一节的主题：24/41。）


- **§7 自研匿名函数检测器** ❌：论文用一个自研检测器找「匿名函数相关」的并发 bug。这需要自己实现
  一个静态分析器，工作量独立于复现，且论文对该工具的规则描述不足以照着实现，**本轮不在范围**。
- **人工判读 3,211 条候选** ⬜：论文靠人读 commit 和补丁筛出 171 个真 bug。我们直接用 artifact 的
  标注（有声明），不重做人工判读——重做会引入主观偏差，也不可复现。
- **11 关键词过滤的漏斗** 🟡：只做到「数字接近」。全文口径重算 4,544 条候选，按补丁反推 3,105
  （论文 3,211，差 3.3%）；但论文从 3,211 到 171 的人工筛除过程没有复现，漏斗中段是空的。

---

# 三、复现形态：两栏，不能混

这是本仓库最重要的一条口径。同样是「复现成功」，证据强度差很多：

| 形态 | 含义 | 条数 | 哪些 |
|---|---|---:|---|
| **real-repo** | 上游函数本体原样执行，只写驱动 | **11** | `boltdb-392`、grpc 793/1293/1424/1459/1850、`etcd-4033`/`4474`/`6278`、`moby-8909`、`moby-256` |
| **minimal** | 按补丁还原调用序列，标准库重写成几十行 | **8** | `etcd-4679`/`5509`/`6937`、`moby-27782`、`moby-28682`、`kubernetes-30872`、`kubernetes-36377`、`cockroachdb-17112` |
| 未标注 | 早期案件，现有文档没写形态 | 5 | `boltdb-341`、`boltdb-7fb06fee`、`grpc-1667`、`grpc-1687`、`moby-17176` |

**minimal 能证明什么。** 证明「这段调用序列会自锁 / 会读到脏状态」，以及「打上补丁后不再发生」。
这对 Table 6/7 那类**机理分类**是足够的证据。

**minimal 不能证明什么。** 不能证明「上游程序真实运行时一定以同样方式失败」——真实环境里可能有
别的 goroutine 恰好化解、可能先在别处崩、可能被上层超时掩盖。所以它不能替 Table 8 记检出。

**`moby-27782` 是个特例。** 我们试过把它做成 real-repo，但复现出的挂起落在 `fsnotify` 的
`sync.Cond.Wait`，不在补丁改的那一行，跟修不修无关——**结论不成立**，所以退回 minimal，
不计入 real-repo。依据与命令在 [code/cases/real-repo-notes.md](code/cases/real-repo-notes.md)。

---

# 四、分类原则

| | blocking（论文 §5） | non-blocking（论文 §6） |
|---|---|---|
| 表现 | 进程卡住、不推进 | 进程总能跑完 |
| 典型信号 | `fatal error: all goroutines are asleep - deadlock!`、`go test` 超时 | 不加 `-race` 就静默；加了才有 `WARNING: DATA RACE`，或中途 panic |
| 判据 | buggy 必须卡死、fixed 必须干净通过 | buggy 必须报竞争/崩溃、fixed 必须干净 |
| 常见坑 | 超时不等于 bug——先排除环境导致的 Dial 卡死 | 单跑一次可能抽到「恰好没崩」，必须统计多次 |

按这个判据，仓库里 blocking 24 个 bug 点（22 个目录，其中 `etcd-6873-double-lock/`、
`kubernetes-62464-20697/` 各含两条）、non-blocking 11 个目录。逐条的负责人与症状见
[code/cases/README.md](code/cases/README.md)。

---

# 五、目录 / Layout

```
.
├── code/
│   ├── analysis/        P0–P2 分析脚本（挖提交、AST 静态统计、与论文比对、可行性筛选）
│   ├── harness/         复现驱动（p4_case.sh / p4_probe.sh / p4_deps.sh / 08_repro_boltdb.sh 等）
│   ├── tools/           goast：Go AST 统计工具
│   ├── extension/       扩展实验：并行度(GOMAXPROCS)对触发率/强度与 -race 检出的影响（980 次）
│   └── cases/
│       ├── blocking/        22 个目录 / 24 条（论文 §5）
│       ├── non-blocking/    11 个目录 / 11 条（论文 §6）
│       └── real-repo-notes.md   real-repo 两条的虚拟机环境与三个工具链坑
├── data/                跨 case 的数据：41 条目标、44 条可行性、bug 表、repo.lock.tsv、tables/
├── docs/                流程与口径
│   ├── PLACEMENT.md          放置规则
│   ├── MIGRATION.md          搬迁对照
│   ├── COMPLETION-STATUS.md  19 项实验逐项对照（本文件 §2 的来源）
│   ├── REPRODUCTION-TABLE.md 41 → 24 的逐条明细与缺口清单
│   ├── PRESENTATION-REQUIREMENTS.md  答辩要求拆解
│   └── BATCH-11-18.md / BATCH-11-21.md  两批补充复现的记录
├── report/
│   ├── appendix/        P0/P1/P2/P4/P6 六篇 + Table 3、Table 6–11、gRPC-C 对照
│   └── figures/         Fig 2 / Fig 3 / Fig 4（SVG + 论文原图对照）
└── results/
    ├── data/            repro_summary.csv（33 条复现记录的机器可读总表）
    ├── attempts-11-21/  三条 etcd 的负面结果（尝试过、没复现）
    ├── logs/            （空占位）单条 bug 的日志随 case 走
    └── shots/           （空占位）截图随 case 走
```

**一条 bug 一个自包含目录**是关键约定：说明、可运行代码、原始日志、截图都在
`code/cases/<类>/<bug>/` 里，能单独复跑，也不会出现「代码在 A、证据在 B」的断链。
代价是 `results/logs/` 与 `results/shots/` 不再集中存放，保留为占位。

---

## 5.5 环境部署步骤 / Setup

> 以下命令按顺序执行，全部在仓库根目录下运行。Windows 请用 Git Bash 或 WSL，`make` 与 `.sh` 依赖 bash。

**Step 1 — 克隆仓库**

```bash
git clone https://github.com/FrankWu15/cs340-paper-replication.git
cd cs340-paper-replication
```

**Step 2 — 系统依赖**

```bash
sudo apt-get install -y build-essential git python3 python3-pip   # Debian/Ubuntu
python3 -m pip install openpyxl                                   # 分析脚本唯一第三方依赖
```

**Step 3 — Go 工具链（两套，缺一不可）**

| 用途 | 版本 | 安装方式 |
|---|---|---|
| 分析脚本、goast、minimal 复现体（纯标准库） | 任意 ≥ 1.18（推荐 1.20+） | 官方安装包，落到 PATH，记为 `GO_MODERN` |
| grpc-go（2018 前后） | 1.10.8 | 解压到 `/usr/local/go1.10.8`，记为 `GO_LEGACY` |
| boltdb（李振炜那套） | 1.6.4 | 解压到 `/usr/local/go1.6.4` |
| moby 1.3 / k8s 1.6 真实源码 | 1.5.4 / 1.7.6 | 解压到 `/usr/local/go1.5.4`、`/usr/local/go1.7.6`；编译需 `CC=gcc-nopie` 包装 |

老版本 Go 一律从 `https://go.dev/dl/` 的历史版本页取，不要用 apt 的 `golang`（版本太新，2018 年的代码编不过）。

**Step 4 — 写本机路径（不改也能跑，建议改）**

```bash
cp code/harness/local.env code/harness/local.env.bak   # 先备份模板
# 在 code/harness/local.env 里按注释填：REPO_ROOT / GO_MODERN / GO_LEGACY / BIN_DIR / OUT_DIR
# 个人路径请另存为 *.local.env，该文件已被 .gitignore 屏蔽，不会误提交
```

**Step 5 — 拉 6 个上游仓并钉到论文 commit（约 430MB，首次 10–30 分钟）**

```bash
bash code/harness/00_setup_repos.sh
bash code/harness/00_pin_exact.sh
```

或走根 Makefile（等价）：`make setup`

**Step 6 — 校验部署是否成功（这一步不过，后面所有数字都不可信）**

```bash
python3 code/analysis/check_pins.py     # 期望：6/6 仓库 commit 数与其论文 Table 1 一致
make test                               # check-pins + artifact 解析
```

**Step 7 — 生成 bug 表并跑第一条 case 验证环境**

```bash
python3 code/analysis/00_parse_artifact.py       # -> data/bug_table_*.csv、data/bugs_master.csv
cd code/cases/blocking/boltdb-392 && bash scripts/run_experiments.sh
# 期望：buggy 侧出现 "fatal error: all goroutines are asleep - deadlock!"，10 轮约 100 秒
```

**Step 8 — 之后按需跑**

```bash
make cases                              # 列出 33 个 case
make case CASE=blocking/grpc-793        # 跑单条
make goast && make static && make compare   # P2 静态统计与 Table 2/4 对照
```

> ⚠️ 旧版 `code/harness/run.sh` 仍按旧布局写：它 `source repro/scripts/_paths.sh`、调用
> `repro/scripts/*.py`，而 `repro/` 已被 `.gitignore` 屏蔽、脚本实际位于 `code/analysis/` 与
> `code/harness/`。**新克隆的仓库直接执行 `bash code/harness/run.sh help` 会失败**——这是
> 统一布局时漏改的地方，修法见仓库根 `run.sh`（修正版，直接覆盖同名文件）与根 `Makefile`。
> 相关脚本还有两处旧路径需要同步改：`code/analysis/check_pins.py` 的锁文件应指向
> `data/repo.lock.tsv`（当前写死为仓库根的 `repo.lock.tsv`，新克隆里不存在）；
> `07_audit_bug_table.py` 的 `--data-dir/--report` 默认值仍是 `repro/data`、`repro/out`。
> 具体改法见 `run.sh` 文件末尾的补丁清单。

---

## 5.6 上游来源、初始 commit 与许可证 / Provenance & License

**论文与 artifact**

| 项 | 内容 |
|---|---|
| 论文 | Understanding Real-World Concurrency Bugs in Go（Tu, Liu, Song, Zhang；ASPLOS'19） |
| 论文 PDF | https://songlh.github.io/paper/go-study.pdf |
| 官方 artifact | https://github.com/system-pclub/go-concurrency-bugs |
| 论文 artifact 数据表 | `bug table.xlsx`（由 `00_parse_artifact.py` 解析为 `data/bug_table_*.csv`） |

**6 个被测上游仓库及其锁定 commit**（与 `data/repo.lock.tsv` 逐字一致，这是「初始代码提交版本」的权威来源）

| app | 上游仓库 | 锁定 commit | 日期 | commit 总数（与论文 Table 1 对照） | clone 方式 |
|---|---|---|---|---|---|
| boltdb | https://github.com/boltdb/bolt.git | `fd01fc79c553a8e99d512a07e8e0c63d4a3ccfc5` | 2018-03-02 | 816 / 816 ✅ | full |
| etcd | https://github.com/etcd-io/etcd.git | `346589edd1dcb04016594774cef0c0273eeaeb60` | 2018-05-21 | 14101 / 14101 ✅ | full |
| grpc-go | https://github.com/grpc/grpc-go.git | `f66923519395abb416ec5da1ed0db04588a9dfb6` | 2018-05-21 | 2528 / 2528 ✅ | full |
| docker (moby) | https://github.com/moby/moby.git | `9bd5d9912f0cb4fe22b994ac1e7e10038e3be65a` | 2018-05-22 | 35149 / 35149 ✅ | treeless |
| cockroachdb | https://github.com/cockroachdb/cockroach.git | `cc4511e1be866da968b94432d7537cf2bba5af3b` | 2018-05-22 | 29485 / 29485 ✅ | treeless |
| kubernetes | https://github.com/kubernetes/kubernetes.git | `1f0d9505790c4793d5fbb64bfa20241ff739fc6b` | 2018-05-22 | 65684 / 65684 ✅ | treeless |

**许可证**

| 范围 | 许可证 |
|---|---|
| 本组新增内容（驱动脚本、`code/analysis`、`code/tools/goast`、实验数据、图表、文档） | MIT，见根目录 `LICENSE` |
| boltdb/bolt | MIT |
| etcd-io/etcd、grpc/grpc-go、moby/moby、kubernetes/kubernetes | Apache-2.0 |
| cockroachdb/cockroach | CockroachDB Community License（含 BSL 条款），非 OSI 标准开源 |
| 论文原文与官方 artifact | 版权归原作者，本仓库不分发，仅链接引用 |

**上游源码不分发**：6 个仓库由 `00_setup_repos.sh` 在本机克隆，已被 `.gitignore` 排除（`6app/`、`repos/`、`upstream-repos/`、`src/`），任何人复跑需自行遵守上述各仓库许可证。

---

## 5.7 相对上游的改动清单 / Modified files vs upstream

**约定**：`real-repo` = 上游函数本体原样执行，只新增驱动，不改被测源码；`minimal` = 按补丁还原调用序列，标准库重写成几十行，**不引入上游源码**；`未标注` = 早期案件，现有文档未记形态。

### A. `code/cases/` —— 33 个 case 目录

| case 目录 | 与上游的关系 | 形态 |
|---|---|---|
| `blocking/boltdb-392` | 上游 bolt 源码 + 新建驱动与实验脚本；本体未改 | real-repo |
| `blocking/boltdb-begin-lock-leak` | 集合外（boltdb commit `defdb743c`），独立复现体 | 待确认 |
| `blocking/cockroachdb-1cc69980` | 集合外，按补丁还原调用序列 | 待确认 |
| `blocking/etcd-4033` | 上游 etcd 源码 + 新建驱动 | real-repo |
| `blocking/etcd-4474` | 上游 etcd 源码 + 新建驱动 | real-repo |
| `blocking/etcd-4679` | 按补丁还原调用序列，标准库重写 | minimal |
| `blocking/etcd-5509` | 按补丁还原调用序列，标准库重写 | minimal |
| `blocking/etcd-6278` | 上游 etcd 源码 + 新建驱动 | real-repo |
| `blocking/etcd-6873-double-lock` | 集合外（etcd #6873 + double-lock，共 2 条）；真实源码 | real-repo |
| `blocking/etcd-6937` | 按补丁还原调用序列，标准库重写 | minimal |
| `blocking/grpc-793` | 上游 grpc-go 源码 + 官方测试驱动 | real-repo |
| `blocking/grpc-1293` | 同上 | real-repo |
| `blocking/grpc-1424` | 同上（另有许汝轩的独立证据） | real-repo |
| `blocking/grpc-1459` | 同上，探针注入 | real-repo |
| `blocking/grpc-1850` | 同上，概率型（8/50） | real-repo |
| `blocking/kubernetes-30872` | 按补丁还原调用序列 | minimal |
| `blocking/kubernetes-62464-20697` | 集合外（#62464 + #20697，共 2 条），最小复现 | minimal |
| `blocking/moby-0d9e543` | 集合外，docker 源码片段 | 待确认 |
| `blocking/moby-17176` | 早期案件 | 未标注 |
| `blocking/moby-256` | 上游 moby 1.3 源码 + 老 Go 1.5.4 工具链 | real-repo |
| `blocking/moby-27782` | 试过 real-repo 失败后退回最小复现（挂起点与补丁无关） | minimal |
| `blocking/moby-8909` | 上游 moby 源码 + 老 Go 工具链 | real-repo |
| `non-blocking/boltdb-341` | 早期案件；补丁自带测试无效，改用独立探针 | 未标注 |
| `non-blocking/boltdb-7fb06fee` | 早期案件 | 未标注 |
| `non-blocking/cockroachdb-17112` | 按补丁还原调用序列 | minimal |
| `non-blocking/etcd-4997` | 集合外；`-race` 实测，含 `real-source-evidence/` | 待确认 |
| `non-blocking/grpc-1546` | 集合外，WriteStatus 竞争 | 待确认 |
| `non-blocking/grpc-1667` | 早期案件 | 未标注 |
| `non-blocking/grpc-1687` | 早期案件（首跑曾因测试包目录填错记为 `NOTRUN`） | 未标注 |
| `non-blocking/kubernetes-36377` | 按补丁还原调用序列 | minimal |
| `non-blocking/kubernetes-9926` | 集合外；`-race` 实测 | 待确认 |
| `non-blocking/moby-28682` | 按补丁还原调用序列 | minimal |
| `non-blocking/moby-2d21996` | 待确认（疑为集合外 Moby #16309） | 待确认 |

辅助文件（非 case）：`code/cases/README.md`（逐条负责人与症状）、`code/cases/real-repo-notes.md`（real-repo 的虚拟机环境与三个工具链坑）、`code/cases/non-blocking/{make_figures.py, run_race.sh, xu-2684-nonblocking-overview.md}`。

### B. `code/` 其余新增内容（全部为本组原创）

| 路径 | 内容 |
|---|---|
| `code/analysis/00_env_report.py` … `09_fig23.py` | P0–P6 分析流水线：artifact 解析、关键词挖掘、静态原语统计、与论文 Table/Figure 逐格对照、生命周期 CDF、可行性筛选、bug 表审计、原语演化、Fig 2/3 复现 |
| `code/analysis/{check_pins.py, extract_fig23.py, _paths.sh, local.env, README.md}` | commit 对齐校验、PDF 矢量曲线反解、路径与环境变量、脚本说明 |
| `code/analysis/grpc-c-creation`、`grpc-c-primitives`、`table3-dynamic` | 论文 §3.1/§3.2 的 C 侧对照（线程创建点、`gpr_mu_*` 746 次、Table 3 的 5.06 比值） |
| `code/tools/goast` | 自研 Go AST 统计器（5 类同步原语、goroutine 创建点） |
| `code/harness/p4_case.sh`、`p4_probe.sh`、`p4_deps.sh`、`p4_grpc_logs.sh` | A 档官方测试驱动 / B 档探针驱动 / 依赖拉取 / grpc 批量日志 |
| `code/harness/00_setup_repos.sh`、`00_pin_exact.sh` | 6 仓克隆与 commit 钉死 |
| `code/harness/08_repro_boltdb.sh`、`xu_boltdb_setup.sh`、`xu_boltdb_run.sh` | boltdb 两条的专用复现（Go 1.6.4） |
| `code/harness/{Makefile, run.sh, local.env, _paths.sh, README.md}` | 上层封装与环境模板（`run.sh` 路径待修，见 5.5 末尾） |
| `code/p5_run_one.sh` | P5 检测器评测的单条入口 |
| `code/extension/` | 扩展实验：GOMAXPROCS 扫描对触发率 / 强度与 `-race` 检出率的影响（5 个 bug、980 次运行） |

### C. 数据与文档（本组原创）

| 路径 | 内容 |
|---|---|
| `data/repo.lock.tsv` | 6 仓锁定 commit（上表来源） |
| `data/artifact_manifest.csv` | 官方 artifact 文件清单与来源记录 |
| `data/bug_table_blocking.csv`、`data/bug_table_non_blocking.csv`、`data/bug_table_application.csv`、`data/bugs_master.csv` | 由官方 artifact 解析出的 bug 表（41 条目标 / 44 个补丁 commit） |
| `data/repro_targets.csv`、`data/etcd_targets.csv`、`data/docker_targets.csv`、`data/feasibility_44.csv` | 41 条复现目标、各应用细表、44 条可行性筛选结果 |
| `data/tables/*.csv` | Table 6/7/9/10/11 重算结果（脚本内置论文数字自检） |
| `data/evolution_primitive_usage.csv`、`data/fig2_paper_raw.csv`、`data/fig3_paper_raw.csv`、`data/fig23_compare.csv` | Fig 2/3 的原语演化实测、论文原图反解、逐点对照 |
| `data/bug_lifetime.csv`、`data/lifecycle_cdf.csv` | Fig 4 的 bug 生命周期与 CDF |
| `data/grpc_c_creation_sites.csv`、`data/table3_dynamic.csv` | gRPC-C 线程创建点、Table 3 的动态 goroutine 实测 |
| `results/data/repro_summary.csv` | 33 条复现记录的机器可读总表 |
| `results/attempts-11-21/` | 3 条 etcd 的负面结果（试过未复现，不计入分子） |
| `report/appendix/*.md`、`report/figures/*.svg` | 六篇附录（P0/P1/P2/P4/P6、Table 3、Table 6–11、gRPC-C 对照）与图 |
| `docs/{PLACEMENT,MIGRATION,COMPLETION-STATUS,REPRODUCTION-TABLE,PRESENTATION-REQUIREMENTS,BATCH-11-18,BATCH-11-21}.md` | 放置规则、搬迁对照、19 项实验逐项对照、41→24 逐条明细、答辩拆解、两批补充记录 |

### D. 被 `.gitignore` 排除、不随仓库分发的部分（不算改动）

`6app/`、`repos/`、`upstream-repos/`、`src/`（上游源码，约 427MB）、`code/harness/_work/`（构建快照，约 14MB）、`*.pdf`（论文 PDF，版权原因）、`*.exe/*.test/*.so` 等编译产物、`*.local.env`（本机路径）。

---

# 六、怎么跑

环境分两套，取决于被测代码的年代：

| 被测对象 | 工具链 | 模式 |
|---|---|---|
| grpc-go（2018 前后） | Go 1.10.8，`GOROOT=/usr/local/go1.10.8` | `GO111MODULE=off`，GOPATH |
| boltdb（2015 前后，许汝轩那套） | Go 1.6.4 | GOPATH |
| moby 1.3 / k8s 1.6 真实源码 | Go 1.5.4 / 1.7.6，需 `CC=gcc-nopie` 包装 | GOPATH（`vendor/src` 布局） |
| 其余 minimal 复现体 | Go 1.8~1.26 均可（纯标准库） | module |

```bash
# grpc 官方测试类（793 / 1293 / 1424 / 1687）
cd code/cases/blocking/grpc-793 && bash run.sh

# 探针类（1459 / 1667 / 1850）
cd code/cases/blocking/grpc-1459 && bash run.sh 3 30
cd code/cases/blocking/grpc-1850 && bash run_loop.sh 50   # 这条按概率触发，3 次看不出来

# 吴德诚的工程
cd code/cases/blocking/boltdb-392 && bash scripts/run_experiments.sh

# boltdb 两条（李振炜那套）
bash code/harness/08_repro_boltdb.sh

# 11-21 补充的 7 条：每个目录自带 run.sh，目录名自动推断
cd code/cases/blocking/moby-8909        && RUNS=3 bash run.sh
cd code/cases/blocking/moby-256         && RUNS=3 bash run.sh
cd code/cases/blocking/moby-27782       && RUNS=3 bash run.sh
cd code/cases/blocking/kubernetes-30872 && RUNS=3 bash run.sh
cd code/cases/non-blocking/moby-28682   && RUNS=3 bash run.sh
cd code/cases/non-blocking/kubernetes-36377 && RUNS=3 bash run.sh
cd code/cases/non-blocking/cockroachdb-17112 && RUNS=3 bash run.sh

# real-repo 两条要连虚拟机（上游源码 + 老版本 Go）
bash code/cases/blocking/moby-8909/run_real.sh
bash code/cases/blocking/moby-256/run_real.sh
```

这 7 条的判定写在首行：`VERDICT: DEADLOCK`（卡住超过阈值，退出码 2）、`VERDICT: BUG`
（逻辑断言失败，退出码 3）、`VERDICT: OK`（退出码 0）。判定结果同时写进各案自己的
`results/verdict.txt`，`buggy 有失败 + fixed 0 失败` 才算 `REPRODUCED`。

`run.sh` 的仓库路径用 `P4_REPO` 覆盖，默认 `$HOME/gopath/src/google.golang.org/grpc`。
判定口径（`PASS`/`FAIL`/`TIMEOUT`/`NOTRUN`/`ERROR`/`DEADLINE`）以 `code/harness/README.md` 为准。

---

# 七、预期输出 / Expected output

跑完一个 case，应该能对上下面这些东西。产物形态按执行范式分四类，都是仓库里已有的真实格式。

## 7.1 判定六态

| 值 | 含义 | 谁产出 |
|---|---|---|
| `PASS` | 测试 / 程序正常完成 | `p4_case.sh`、`run.sh` |
| `FAIL` | 测试断言失败或 panic | 同上 |
| `TIMEOUT` | 超出单次超时，进程被 kill | 同上 |
| `NOTRUN` | `-run` 正则没匹配到任何测试却输出 `ok`，**不能算通过** | `p4_case.sh` |
| `ERROR` | 编译失败、仓库缺失等环境错误 | 同上 |
| `DEADLINE` | RPC 卡到测试自身 deadline（需 `P4_DEADLINE_HIT=1` 才计入） | `p4_case.sh` |

## 7.2 四种产物形态

| 形态 | 文件 | 出现的 case |
|---|---|---|
| 逐次判定汇总 | `logs/summary.txt` | grpc 全部（793 / 1293 / 1424 / 1459 / 1546 / 1667 / 1687 / 1850） |
| 单行结论 | `results/verdict.txt`，如 `buggy=HANG fixed=PASS` | 11-21 补充的 minimal 双二进制 case |
| 逐轮机械可读 | `results/summary.csv`，含 `exit_code`、`wall_clock_ms`、`deadlocked` | boltdb-392、etcd-6873、k8s-62464、cockroachdb-1cc69980 |
| 机器可读总表 | `results/data/repro_summary.csv`（33 行，跨全部 case） | 全仓库 |

## 7.3 真实样例

Go 原生检测器类，`code/cases/blocking/boltdb-392/results/raw/buggy-01.log` 末尾：

```
fatal error: all goroutines are asleep - deadlock!
```

同一 case 的 `results/summary.csv`：

```
mode,run,exit_code,wall_clock_ms,deadlock_reported,timed_out,last_trace_ms,result_line,log_file
buggy,01,2,422,1,0,14.492,"NA",results/raw/buggy-01.log
```

`-race` 类，`code/cases/non-blocking/etcd-4997/results/real-source-evidence/sample_race_report.log`：

```
WARNING: DATA RACE
Write at 0x00c0000c6048 by goroutine 8:
  main.(*consistentIndex).setConsistentIndex()
```

命中时退出码是 **66**，不是 0 —— 这是区分「跑了但没命中」和「干净通过」的关键。

## 7.4 什么算「这一条复现成功」

- **blocking**（论文 §5）：buggy 侧必须卡住（`TIMEOUT` 或 Go 原生 deadlock、exit 2），fixed 侧干净退出；
- **non-blocking**（论文 §6）：buggy 侧必须报竞争或崩溃（`WARNING: DATA RACE` / exit 66、SIGSEGV、panic），fixed 侧干净；
- `NOTRUN` 不算通过，超时也不等于 bug —— 先用 fixed 侧和一次空跑排除环境导致的 Dial 卡死；
- 概率型 bug 跑 3 次看不出来是正常的（`grpc#1850` 是 8/50），要看多次统计，不能只报单次；
- 每条 case 的期望结论对照 [results/data/repro_summary.csv](results/data/repro_summary.csv) 的 buggy / fixed 两列；细节在 `code/cases/<类>/<bug>/README.md`。

---

# 八、运行耗时 / Runtime

口径先说清楚：下表墙钟是**按脚本参数推算的上限**（轮次 × 单次超时 × 两侧），不是实测中位数；
**不含**首次拉 6 个上游仓、装 Go 1.5.4 / 1.6.4 / 1.7.6 / 1.10.8 老工具链、老项目首次编译的时间。
唯一有完整实测记录的是 `boltdb-392`：40 次试验共约 **75 秒**
（`code/cases/blocking/boltdb-392/report/report.md` 第 67 行，每条墙钟在 `results/summary.csv`）。

| 执行范式 | 代表 case | 脚本参数 | 单条墙钟上限 |
|---|---|---|---|
| 上游官方测试 | grpc-793 / 1459 / 1667 | 3 次 × 30s × 2 侧 | ≈ 3 分钟 |
| 同上 | grpc-1293 / 1424 / 1687 | 3 次 × 60s × 2 侧 | ≈ 6 分钟 |
| 同上 | grpc-1546 | 3 次 × 120s × 2 侧 | ≈ 12 分钟 |
| 同上（概率型） | grpc-1850 | 50 次 × 40s × 2 侧 | 上限 ≈ 67 分钟，命中即返回，通常 3~5 分钟 |
| Go 原生检测器 | boltdb-392 | 10 轮 × 5s × 2 模式 | ≈ 100 秒（实测 75 秒） |
| 同上 | kubernetes-62464-20697（2 条 bug） | 20 轮 × 5s × 2 模式 | ≈ 7 分钟 |
| 同上 | etcd-6873-double-lock（2 条 bug） | 20 轮 × 8s × 2 模式 | ≈ 11 分钟 |
| 同上 | cockroachdb-1cc69980 | 20 轮 × 2 侧，无外层 timeout | 秒级，主要时间在 `go build` |
| minimal 双二进制 | 11-21 补充的 7 条 | 3 轮 × 2 侧，watchdog 2~10s | ≈ 1~2 分钟 |
| real-repo（连虚拟机 + 老 Go） | moby-8909 / moby-256 | 单次编译 + 运行 | 首编 10~20 分钟，之后秒级 |
| `-race` 概率统计 | etcd-4997 / kubernetes-9926 | 20 轮 × 5000 iter，双 Go 工具链 | 实测约 12 秒完成全部 120 次运行 |

**从零跑完整个仓库**：33 个 case，含 clone、装多套 Go、老项目首编，累加约**半天到一天**；
只重跑已编译好的核心 case，约 **2~3 小时**。

想快速验证而不等满轮，这些脚本支持压参数：

```bash
REPEAT=3 TIMEOUT_SEC=2s bash scripts/run_experiments.sh   # boltdb-392 / etcd-6873 / k8s-62464 这一族
RUNS=1 bash run.sh                                        # minimal 双二进制这一族
N=3 ITERS=100 bash scripts/run_experiments.sh             # etcd-4997 / k8s-9926 这一族
bash run.sh 1 10                                          # grpc 类：1 轮 × 10s
```

自己掐表用 `/usr/bin/time -p bash run.sh`，别用 shell 内置 `time` 的默认输出（不好对比）。

---

# 九、已知限制

- **41 条里还剩 17 条**：etcd 7、docker 3、grpc 3、kubernetes 2、cockroachdb 1、boltdb 1。
  其中 3 条（etcd#3593 / #8183 / #3060）是**试过没复现**，负面结果留在
  `results/attempts-11-21/`，按口径不计入分子。
- **Table 8 的 real-repo 分母只有 6**，Table 12 只有 6；两张表都不能拿 minimal 的结果去凑。
- **Table 3 存活时间列口径不可对齐**，只报了比值列（5.06 vs 5）。
- **Fig 2/3 里 CockroachDB 形状不符**（MAE 3.3 pp、r≈0），与 Table 4 里它 Total −18% 是同一件事，
  已如实标注，没有为了好看去调参。
- **两条 bug 有两人各自的证据**：`boltdb#341`、`grpc#1424`，两套日志并存、互为交叉验证。
- **部分 case 是机制级最小复现**，不是把 Docker / Kubernetes / etcd 整个跑起来；各 README 都写了
  缩比范围，不夸大。
- **阶段性总述未入库**：早期按学号分目录的几份 README 已并入各 case README 与本文件，
  不再单列，避免同一份数据出现两处口径。

## 协作约定 / Commit convention

课程按周检查每个人的实质性提交，**commit message 必须带学号 + 姓名**，否则该周的贡献无法认定。

One-time setup per clone (use the email bound to your own GitHub account, so the commit links
to your profile):

```bash
git config user.name  "<你的姓名拼音>"
git config user.email "<你 GitHub 账号绑定的邮箱>"
```

Branching: work on `main` is fine for this size of project. Rebase before pushing if the
remote has moved; do not force-push a commit that someone else has built on.
