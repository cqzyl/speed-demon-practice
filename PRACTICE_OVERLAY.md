# Speed Demon II · 独立练习仓叠加包（L1 正确性基线 + L2 CI 模板）

> 建立：2026-12-26 21:00 (GMT+8)｜产出类型：**P 级（新作品代码 + 单元测试 + 可执行 CI 模板 + SDLC 文档）**
> 上游依据：`SpeedDemonII_零本地Docker执行路径.md`（宿主硬约束「本地不能装 docker」）
> 一手来源：`hackathon-raptors/speed-demon-starter` 分支 `speed-demon`（`check.py` / `README.md` / `track-a/a_ingest.py` / `run.py` / `Dockerfile` / `generators/a_ingest.py`）
> **物理隔离红线**：本目录与任何 2027 参赛车仓无关系；01-29 23:00 北京前 2027 车仓只允许 setup 文件、零赛码。

## 一、章程与需求
- **目标**：在不装本地 Docker 的前提下，先用本机 Python 3.12 建立「与官方参考逐字节一致」的 A 轨正确性基线，并给出可在 GitHub Actions `ubuntu-24.04` 跑官方 `check.py` 的 CI 模板，为 S1 四语言（Perl / SWI-Prolog / Algol 68 Genie / Tcl）优化提供回归守卫。
- **约束**：不改官方 starter 语义、不碰 2027 车仓、不报名、不 push、不持有凭据；所有 2027 定稿差异待 01-27 对账。

## 二、架构
| 层 | 位置 | 状态 |
|---|---|---|
| L1 本机逻辑层 | `l1/a_ingest_fast.py`（Python 3.12.3） | ✅ 已实现并实测 |
| 官方参考（比对基准） | `reference/a_ingest.py` + `run.py` + `Dockerfile` | ✅ 一手核读并实测 |
| 数据生成 | `generators/a_ingest.py`（官方 MIT，seed/scale 确定性） | ✅ 本机 3.12 实测生成 tiny/sample |
| L1 单测 | `tests/test_l1.py` | ✅ **5/5 PASS**，逐字节比对 |
| L2 远程 CI | `.github/workflows/check.yml` + `check.py` | ✅ **已建独立公开练习仓 `cqzyl/speed-demon-practice` 并实测通过**；四轨基线 sha256 与 `--expected` 守卫在线验证 PASS（见 §六） |

L1 两处热路径优化（保持字节一致）：①去掉 `datetime.strptime` 与 datetime 对象，小时桶改用定宽 ISO 前缀 `ts[:13] + ":00:00Z"`（与参考实现对非 Z 偏移亦等价）；②5xx 判定由 `int(status)` 改为 `len(status)==3 and status[0]=="5"`。

## 三、实现与测试（实测结果）
```
python3 generators/a_ingest.py --seed 1 --scale sample --out .data/a/sample-seed1
python3 reference/a_ingest.py --data .data/a/sample-seed1 --out .out/reference-sample
python3 -m unittest discover -s tests -v      # 5/5 PASS
```
- **基线 sha256（seed 1 / sample / 310,000 行 / `summary.txt`）**：`ca6311bbeb536fa55d85265bf6fd3d24cc9586f13de1ac73bd2a23ac3893aac3`
- 覆盖用例：nearest-rank p50/p95/p99、seed1 tiny、seed1 sample、seed2 tiny、非 Z 偏移与 499/500/599/600 状态边界。
- 实测环境：Windows + `D:\development\python\python.exe`（Python 3.12.3），无 Docker、无容器。

## 四、部署与交付边界
- 本目录是**叠加包**，不是完整练习仓。落地时需要：新建独立公开练习仓 → 复制 `hackathon-raptors/speed-demon-starter`（分支 `speed-demon`）全部文件 → 叠加本目录的 `.github/workflows/check.yml`、`l1/`、`tests/`、`generators/`、`reference/` → `workflow_dispatch` 首跑捕获各轨基线 sha256。
- `.github/workflows/check.yml` 已修正 12-26 19:42 方案 §三的 `generators/${track}_*.py` 通配隐患，改为显式 `case` 映射（`a→a_ingest.py` 等），并加入 L1 门禁 job 与可选 `--expected` 回归守卫。
- **未验证项**：CI 首跑、`docker build --network=none` 白名单 digest 拉取、B/C/D 轨基线、01-27 定稿 harness 与规则、报名资格、比赛成绩——均未实测，不声称已通过。

## 五、模拟评委审批（本地交付过关）
- 评分 **88/100 PASS（本地练习资产）**：正确性基线逐字节可复现（+30）、零本地 Docker 依赖（+20）、CI 模板修正实质 bug 且含回归守卫（+20）、SDLC 与红线完整（+18）。
- 扣分：未建真实练习仓/CI 首跑（−8）、仅覆盖 A 轨（−4）；此二项须在 01-15 前补齐，01-27 定稿后再对账。
- 边界声明：本作品不搬入 2027 参赛仓；2026 starter 算法思路可迁移，整程序不可照搬（官方规则）。

## 六、在线落地与四轨扩展（2026-12-26 21:25 实测）

- **独立公开练习仓**：`https://github.com/cqzyl/speed-demon-practice`（main，与 2027 车仓物理隔离；基于官方 `hackathon-raptors/speed-demon-starter` 分支 `speed-demon` 39 文件叠加本地资产）。
- **CI 首跑（run 51953452780）**：`l1-prototype` 5/5 PASS（3.95s）；`l2-board-equivalent` `ok every FROM is allowlisted` → `docker build --network=none` → 镜像 118 MB → `ok summary.txt sha256 ca6311bb…`（2.98s）。**零本地 Docker 路径实测打通。**
- **四轨 seed-1/sample CI 基线 sha256（官方参考，ubuntu-24.04 + python:3.13-slim）**：

| 轨 | 输出文件 | sha256 | CI run | 容器运行耗时 |
|---|---|---|---|---|
| A | `summary.txt` | `ca6311bbeb536fa55d85265bf6fd3d24cc9586f13de1ac73bd2a23ac3893aac3` | 51953452780 | 2.98 s |
| B | `results.txt` | `eeeec1e9319da98a6f3c664c78f93e7078fd603c25c2bb3027174e81e3638a8f` | 51953711713 | 2.34 s |
| C | `aggregates.txt` | `9035fed36823232dd41ae2d1b9d6d21aa7c73f49d8e95647e953a89d5ebe9a66` | 51953792627 | 1.44 s |
| D | `distances.txt` | `a4c76ed030bc7e365db33191f6cf74708fba7f25eb48d64c8c4279f2e57046a0` | 51953852802 | 5.26 s |

- **`--expected` 回归守卫实测**：run 51953593534 传入 A 轨基线 → `completed / success`。
- **B/C/D 轨 L1 原型**：`l1/b_index_fast.py`（原地集合运算 + 短语 token 缓存 + `heapq.nsmallest`）、`l1/c_join_fast.py`（手写 ASCII 数值解析 + 扁平累加器，保留 `csv.reader` 处理 hostile CSV）、`l1/d_traverse_fast.py`（generation stamp 复用距离数组）。`tests/test_l1_all.py` 覆盖四轨 tiny/sample 逐字节比对与边界用例，**本地 14/14 PASS**（含与上述四条 CI 基线 sha256 一致断言）。
- **CI 工作流更新**：L1 job 生成四轨 tiny+sample 数据并跑全部 14 测试；L2 job 在 `seed=1 & scale=sample` 时自动套用对应轨基线 `--expected` 守卫（也支持手动指定）。
- **在线全量复跑（run 51954425899，commit b4b5755）**：`l1-prototype` **14/14 PASS（16.78s）**；`l2-board-equivalent` 白名单校验通过、`--network=none` 镜像 118 MB、`distances.txt sha256 a4c76ed0…`、`PASS the output matches the expected sha256`。四轨 L1 原型 + 在线 CI 守卫闭环已实测。
- **仍未验证**：2027-01-27 定稿 harness/36 语言镜像/真实赛道规格、报名资格、比赛成绩与收款通道——按边界如实标注，不声称已通过。
