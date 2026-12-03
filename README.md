# 矩阵乘法并行化与性能测试

本项目用 C++ 实现矩阵生成、文件读写和矩阵乘法，并用同一组样例比较**串行、OpenMP、纯 MPI、MPI + OpenMP** 四种运行配置。Linux 提供 Makefile、Bash 批处理和 PBS 作业；Windows 提供 Visual Studio 工程。实验表格和图已保存在 [`Analyze/output/`](Analyze/output/)。

## 实现与目录

输入为 `A(m×k)` 和 `B(k×n)`，输出为 `C(m×n)`。`Mat` 使用按行分配的 `float**`；当前三个乘法入口都先转置 B，使内层点积沿连续的行元素读取，计算量为 `O(mkn)`。

| Linux 目标   | 源码与职责                                                                                                                                          |
| ---------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| `generate` | [`Generate/Generate.cpp`](Generate/Generate.cpp)：生成一对随机矩阵，并写为 `.bin`                                                                           |
| `serial`   | [`Multiply/Multiply_serial.cpp`](Multiply/Multiply_serial.cpp)：单线程计算                                                                           |
| `myomp`    | [`Multiply/Multiply_omp.cpp`](Multiply/Multiply_omp.cpp)：用 OpenMP 并行计算 C 的各行                                                                   |
| `mympi`    | [`Multiply/Multiply_mpi.cpp`](Multiply/Multiply_mpi.cpp)：rank 0 分发 A 的行块、广播转置后的 B，再回收 C 的行块并写出；各 rank 内部用 OpenMP 分配行。每 rank 设为 1 线程即纯 MPI 对照配置 |

公用矩阵操作位于 [`myMat.h`](myMat.h) 与 [`myMat.cpp`](myMat.cpp)；[`tasks/`](tasks/) 存放作业入口，[`Analyze/`](Analyze/) 存放分析脚本。

## 快速开始

### Linux

在项目根目录操作。构建需要 GNU make 和支持 C++11 的 G++；`myomp`、`mympi` 还需要 OpenMP，`mympi` 另需含 `mpicxx` 和 `mpiexec` 的 MPI 环境。Bash 批处理需要 Bash 4+ 和常用 GNU 工具。Makefile 默认启用 `-O2`，中间产物放在 `.build/`；修改编译器或编译选项后先 `make clean` 再重建。

```bash
make generate serial myomp  # 不需要 MPI；有 MPI 环境时可用 make 构建全部目标
mkdir -p matrices_demo results_demo

./generate --pathA matrices_demo/A_1.bin --pathB matrices_demo/B_1.bin \
  --heightA 8 --widthA 12 --heightB 12 --widthB 6 --min -1 --max 1
./serial --pathA matrices_demo/A_1.bin --pathB matrices_demo/B_1.bin \
  --pathC results_demo/C_1.txt

bash tasks/serial_cal/run.sh --matrices-dir matrices_demo --results-dir results_demo --dry-run
bash tasks/serial_cal/run.sh --matrices-dir matrices_demo --results-dir results_demo
bash tasks/omp_cal/run.sh --matrices-dir matrices_demo --results-dir results_demo --omp-threads 2
```

生成程序要求示例中的八个参数，随机值上下界为整数；矩阵元素按浮点均匀分布生成。乘法程序要求 `--pathA`、`--pathB`，省略 `--pathC` 时写入当前目录的 `C.txt`。单次运行要先创建输出文件的父目录，且 A 的列数必须等于 B 的行数。生成及乘法程序均支持单独传 `--help`；正常完成返回 `0`。

### Windows

用 Visual Studio 打开 [`Generate/Generate.slnx`](Generate/Generate.slnx) 和 [`Multiply/Multiply.slnx`](Multiply/Multiply.slnx)，建议使用 `Release | x64`。生成和乘法 `.exe` 的参数与 Linux 相同，实际路径以构建输出为准。OpenMP 工程已启用 OpenMP；MPI 工程的 x64 Debug 和 Release 也已启用 OpenMP，需要安装 MS-MPI SDK 和运行时。

## 实验输入与运行方式

实验清单 [`matrices/cases.csv`](matrices/cases.csv) 记录了九对输入，每级依次包含方阵、高矩形（`m > n`）和宽矩形（`m < n`），元素范围为 `[-1, 1]`。`A_<id>.bin`、`B_<id>.bin` 的编号与清单对应，**不是实际矩阵阶数**。具体 `m`、`k`、`n` 和 `mkn` 见 [`cases_summary.tex`](Analyze/output/cases_summary.tex)。

| 规模 | 维度范围 | 样例编号 |
| --- | --- | --- |
| 百级 | 100–999 | `100`、`101`、`102` |
| 千级 | 1000–9999 | `1000`、`1001`、`1002` |
| 万级 | 10000–19999 | `10000`、`10001`、`10002` |

### Bash 批处理与 PBS

[`run_batch_calculation.sh`](run_batch_calculation.sh) 扫描数字编号的 A/B 文件，不依赖 `cases.csv`。先检查配对、文件头、文件长度和维度，再对每种模式的每个样例独立启动五次，不在脚本中额外预热或剔除离群值。`--dry-run` 执行前置检查并显示运行命令，不运行乘法。`--profile` 追加阶段计时；`--label` 只标记批次，不修改算法或资源配置。

| 作业目录 | `run.sh` 默认配置（均启用 `--profile`） | `submit.pbs` 请求 |
| --- | --- | --- |
| `serial_cal` | `serial`，单线程 | `nodes=1:ppn=1` |
| `omp_cal` | `myomp`，默认 12 线程 | `nodes=1:ppn=12` |
| `mpi_cal` | `mympi`，12 rank × 每 rank 1 线程 | `nodes=1:ppn=12` |
| `mpi_omp_cal` | `mympi`，12 rank × 每 rank 12 线程 | `nodes=1:ppn=12` |

可直接运行 `bash tasks/<作业目录>/run.sh`，或在项目根目录执行 `qsub tasks/<作业目录>/submit.pbs`（队列和资源语法按集群调整）。默认从 `matrices/` 读入、写到 `results/`；通用脚本也接受 `--matrices-dir`、`--results-dir`。

两个 MPI 作业均启用 `--mpi-bind-core`，脚本对 Open MPI 或 Hydra 启动器使用按核心映射和绑定。按当前 PBS 配置，混合模式是 12 个 rank 各请求 12 个 OpenMP 线程、同一 rank 的线程共享该 rank 所绑核心。若要给每个线程分配独立核心，应先调整调度资源和 MPI 绑定策略；核对实际进程数、每 rank 线程数及绑定信息，再比较性能。

例如，先用小样例测试 2 个 MPI 进程、每进程 1 线程（不使用 PBS 的固定 12 rank 配置）：

```bash
make mympi
bash run_batch_calculation.sh --modes mympi --mpi-processes 2 --mpi-threads 1 \
  --matrices-dir matrices_demo --results-dir results_demo --label mpi2 --profile
```

## 结果文件与计时口径

每次批处理新建 `results/<时间戳>-<标签>-<唯一标识>/`，其中 `runs.csv` 每次调用一行，`summary.csv` 每种模式、每个样例一行。`<模式>/logs/` 保留各次日志，`<模式>/C_<id>.txt` 只保留最后一次成功的结果。脚本检查 TXT 的维度、行列数和有限数值格式，**不做逐元素的数值正确性比较**。五次全成功才写入平均值；失败会保留状态、留空对应计时，整批返回非零状态。

| 字段 | 含义 |
| --- | --- |
| `seconds` / `average_seconds` | 计算耗时：B 转置加乘法；MPI 的乘法阶段取各 rank 局部耗时的最大值，不含数据分发与回收 |
| `total_seconds` / `average_total_seconds` | 程序内总耗时：从读取输入开始，含计算、结果写出和计时范围内的释放；MPI 含打包、分发、广播及回收，以 rank 0 计时 |
| `parallel_fraction` | 纯乘法耗时 ÷ 总耗时；汇总使用五次纯乘法耗时之和 ÷ 五次总耗时之和，不是五个比例的平均值 |

所有耗时单位均为秒。串行总耗时包含 B 转置缓冲区释放，但不含最终释放 A、B、C；OpenMP 包含最终释放。MPI 的分配、纯乘法、释放分别汇报各 rank 的最大值，不能把这些阶段直接相加当作总耗时。进程启动、参数解析、MPI 初始化与退出、批处理脚本的结果校验均不计入上表总耗时。

## 实验结果

下表使用 `serial_entire`、`openmp12`、`mpi12`、`mpi12_omp12` 四批数据的 `average_total_seconds`，每格是对应样例五次成功运行的算术平均值（秒）。`serial_entire` 为有转置的串行基线；旧批次 `serial` 无总耗时列，不用于本表或加速比。

| 样例 | 串行 | OpenMP 12 | MPI 12 × 1 | MPI 12 × 12 |
| --- | ---: | ---: | ---: | ---: |
| 100 | 0.587748 | 0.330554 | 0.351671 | 0.388042 |
| 101 | 0.374552 | 0.186842 | 0.187424 | 0.205730 |
| 102 | 0.348107 | 0.201529 | 0.197360 | 0.201207 |
| 1000 | 66.8366 | 15.8904 | 17.3506 | 17.6724 |
| 1001 | 41.4433 | 11.4600 | 12.8044 | 13.0692 |
| 1002 | 136.474 | 32.0936 | 33.8427 | 34.4372 |
| 10000 | 1317.34 | 237.280 | 409.364 | 227.590 |
| 10001 | 3227.79 | 590.366 | 1124.10 | 479.373 |
| 10002 | 3811.20 | 801.906 | 1420.95 | 572.547 |

- **总流程加速比** = 同样例串行平均总耗时 ÷ 并行配置平均总耗时。百级的最佳观测加速比在 `1.76–2.00×`；千级三个样例均由 OpenMP 12 取得最短耗时（`3.62–4.25×`）；万级三个样例均由混合配置取得最短耗时（`5.79–6.73×`）。
- **转置对照**：按 `average_seconds` 比较 `serial_without_T / serial_entire`，九个样例转置后均更快，即使计入转置本身，计算阶段加速比仍约 `1.08–9.47×`。`serial_without_T` 是历史对照数据，当前 `serial` 没有关闭转置的运行参数。对照图中的 `serial_entire`、`serial_without_T` 分别代表有转置、无转置。
- **串行比例图**用 `f = 1 − (平均转置耗时 + 平均纯乘法耗时) / 平均总耗时`，表示总耗时中除转置和乘法外的实测比例，不是不可并行的理论下限，也不等于 `1 − parallel_fraction`。
- 这些是固定配置、固定输入的批次均值。现有汇总没有记录完整硬件信息或实际绑核日志，不能据此比较跨节点扩展性，也不能把混合配置按 144 个独立核心计算并行效率。

## 分析图表复现

| 输出 | 内容 |
| --- | --- |
| [`average_time.tex`](Analyze/output/average_time.tex)、[`time_comparison.pdf`](Analyze/output/time_comparison.pdf) | 四种配置的平均总耗时表、三种并行配置的分规模对比图 |
| [`speedup.pdf`](Analyze/output/speedup.pdf) | 以 `serial_entire` 为基线的总流程加速比 |
| [`transpose_comparison.pdf`](Analyze/output/transpose_comparison.pdf) | 有无转置的计算耗时对比 |
| [`serial_ratio.pdf`](Analyze/output/serial_ratio.pdf) | 有无转置的实测串行比例 |

分析脚本按 `Analyze/config.yaml` 的路径读取数据。默认读取 `results/<批次名>/summary.csv`，按目录名区分批次，而非 CSV 内的 `label` 或 `mode`。复现时需保留五个带阶段计时的批次目录：`serial_entire`、`serial_without_T`、`openmp12`、`mpi12`、`mpi12_omp12`。批处理新产出的目录带时间戳，需将各模式独立运行所得的 `summary.csv` 整理到对应的实验目录；`cases.py` 另需 `matrices/cases.csv`。仅克隆仓库可查看已生成的 PDF 和 TeX，不能直接重生成历史图表。

在安装 Python 3.10+ 及 `pandas`、`matplotlib`、`PyYAML`、`adjustText`、`Jinja2` 的环境中，从根目录运行下列命令；它们会重写对应分析产物。中文字体由 `Analyze/config.yaml` 配置，无图形界面时可将 `MPLBACKEND` 设为 `Agg`。

```bash
python Analyze/cases.py
python Analyze/average_time.py
python Analyze/speedup.py
python Analyze/transpose_comparision.py
python Analyze/serial_rate.py
```

## 文件格式

- **输入 `.bin`**：文件头依次是行数、列数，随后按行存储单精度浮点元素。常用 x86-64 平台上文件头为两个 4 字节整数，元素为 4 字节 `float`，总长度为 `8 + 4×行数×列数` 字节；C++ 使用本机字节序，批处理以小端 Linux 为目标。
- **输出 `.txt`**：第一行是行数，第二行是列数，随后每行是一行矩阵元素，以空格分隔。输出使用 C++ 流的默认浮点格式，不是无损存储；跨模式做数值比较时应设置误差容限。
- **批量 `.csv`**：UTF-8（带 BOM），日志和结果路径相对于项目根目录。万级样例的输入和 TXT 输出都较大，提交作业前请检查磁盘容量和作业时限。

## 许可证

GNU General Public License 第 3 版，见 [LICENSE](LICENSE)。
