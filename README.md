# 矩阵乘法并行化与性能测试

使用 C++ 实现矩阵生成、文件读写和矩阵乘法，围绕**串行、OpenMP 并行、MPI 并行**三种计算方式开展性能比较。项目提供 Windows、Linux 两套批量脚本，支持随机形状的矩阵对生成、每对五次重复计算、结果保存与耗时汇总。

计算方式由 C++ 源码实现和编译配置决定；批量脚本负责外部调用，不自动切换算法。测试标签用于区分实验批次，例如 `serial`、`openmp12`、`mpi4`。

## 项目目录结构

```text
Mat_Multiplacation/
├── README.md
├── LICENSE
├── Makefile                    # Linux 构建入口
├── myMat.h                     # Mat 结构与矩阵操作声明
├── myMat.cpp                   # 分配、释放、生成、读写和转置
├── Generate/
│   ├── Generate.cpp            # 矩阵对生成程序入口
│   ├── progress_bar.h          # 终端进度条
│   ├── Generate.slnx
│   └── Generate.vcxproj        # Visual Studio 工程
├── Multiply/
│   ├── Multiply_serial.cpp     # 串行入口
│   ├── Multiply_omp.cpp        # OpenMP 入口
│   ├── Multiply_mpi.cpp        # MPI 入口
│   ├── args_parser.h           # 三个入口共用的参数解析
│   ├── Multiply.slnx
│   └── Multiply_{serial,omp,mpi}/ # 各自的 Visual Studio 工程
├── generate_matrices.ps1       # Windows 批量生成
├── benchmark_matrices.ps1      # Windows 五次重复测试
├── run_batch_calculation.sh     # Linux 五次重复测试
├── tasks/
│   ├── generate_matrices.sh    # Linux 批量生成
│   ├── serial_cal/             # 串行计算及可并行比例
│   ├── omp_cal/                # OpenMP 任务
│   ├── mpi_cal/                # MPI 任务
│   └── mpi_omp_cal/            # MPI + OpenMP 任务
├── matrices/                   # 输入矩阵与生成清单
├── results/                    # 结果、日志及性能汇总
├── generate                    # Linux 编译生成的可执行文件
├── serial                      # Linux 串行可执行文件
├── myomp                       # Linux OpenMP 可执行文件
└── mympi                       # Linux MPI + OpenMP 可执行文件
```

迁移到 Linux 时保留源码目录 `Generate/` 和 `Multiply/` 的大小写。Makefile、Bash 和 PBS 脚本被当前 Git 忽略规则排除，需要随源码另行同步。构建中间文件放在 `.build/`，无需将 Windows 的 `.exe`、`.vs`、`x64` 或 Visual Studio 工程配置迁移到 Linux。

## 项目说明

矩阵对满足：

```text
A：m × k
B：k × n
C = A × B：m × n
```

`Mat` 使用 `float**` 按行分配单精度矩阵。共享代码提供随机生成、二进制读写、转置与释放等操作；乘法实现将右矩阵转置，使内层点积能够按行访问数据，基本计算量为 `O(mkn)`。

性能实验比较三种方式：

| 计算方式 | 比较重点 |
| --- | --- |
| 串行 | 作为性能基线 |
| OpenMP | 共享内存多线程计算，比较不同线程数的耗时 |
| MPI | 多进程计算，比较不同进程数及通信开销的影响 |

使用同一组矩阵进行比较，计时范围见下文。每对矩阵重复运行五次，记录全部耗时及算术平均值，不额外预热、不自动剔除异常值。

## Quick Start

以下命令均在项目根目录执行。先用百级矩阵确认编译、计算与结果输出正常，再扩大规模。示例使用 `matrices_demo`，不会覆盖已有的 `matrices` 数据。

### Linux

默认构建需要 GNU make、支持 C++11 和 OpenMP 的 G++、OpenMP 运行库及 MPI 开发环境（含 `mpicxx`）。运行 MPI 版本需要 `mpiexec`，批量脚本需要 Bash 4+。

```bash
# 编译，生成根目录的 generate、serial、myomp 和 mympi
make

# 预览百级三对矩阵的尺寸及生成命令
bash tasks/generate_matrices.sh --levels hundreds --seed 42 \
  --matrices-dir matrices_demo --dry-run

# 正式生成
bash tasks/generate_matrices.sh --levels hundreds --seed 42 \
  --matrices-dir matrices_demo

# 检查配对和五次运行计划，不执行乘法
bash tasks/serial_cal/run.sh --matrices-dir matrices_demo --dry-run

# 使用串行程序执行基准测试
bash tasks/serial_cal/run.sh --matrices-dir matrices_demo
```

### Windows

在 Visual Studio 中打开 Generate 和 Multiply 的解决方案。Generate 单独构建，Multiply 下三个工程分别生成 Multiply_serial.exe、Multiply_omp.exe 和 Multiply_mpi.exe。MPI 的 x64 Debug 与 x64 Release 需要 MS-MPI SDK 和运行时。OpenMP 工程使用 Visual Studio 的 OpenMP 支持。

本次批量运行说明面向 Linux。Windows PowerShell 脚本仍采用旧默认成功码，若用于新编译的程序，需要显式传入 -SuccessExitCode 0。

## 编译与单次运行

### Makefile

所有源码及输出路径均为相对路径。默认使用 `-std=c++11`、`-O2` 和 `-pthread`，`myomp` 和 `mympi` 额外使用 `-fopenmp`。`mympi` 使用 `MPICXX` 指定的编译器，默认为 `mpicxx`。

```bash
make -j4                    # 构建 generate、serial、myomp、mympi
make generate serial myomp  # 只构建无需 MPI 的三个程序
make mympi                  # 单独构建 MPI 版本
make -n                     # 查看默认构建命令
make clean                  # 清理构建产物，保留矩阵和结果
```

Makefile 使用 .d 文件跟踪头文件依赖。切换编译器或优化选项时，先清理再重建。

### 单独生成矩阵对

生成程序接收八组参数；`--min`、`--max` 是整数形式的随机值上下界，实际元素通过浮点均匀分布生成。

```bash
mkdir -p matrices results

./generate \
  --pathA matrices/A_manual.bin --pathB matrices/B_manual.bin \
  --heightA 100 --widthA 200 \
  --heightB 200 --widthB 150 \
  --min -1 --max 1
```

### 单独计算矩阵乘法

```bash
./serial \
  --pathA matrices/A_manual.bin \
  --pathB matrices/B_manual.bin \
  --pathC results/C_manual.txt
```

`--pathA`、`--pathB` 必须指定；省略 `--pathC` 时写入当前工作目录的 `C.txt`。两个程序不会自动创建输出文件的父目录，单独运行时应先创建目录，并确保 `A.width == B.height`。

Windows 单次运行使用对应的 `.exe`，例如 `.\Multiply\x64\Release\Multiply_serial.exe`，参数名称相同。

生成和三个乘法程序的退出码统一为成功 `0`、失败 `1`。单独传 `-h` 或 `--help` 返回 `0`。C++ 读入、分配及写出函数用 `bool` 表示成功或失败。

## 批量矩阵生成

默认生成百、千、万级各三对，共九对、十八个二进制文件。每级的行列维度独立取自以下区间：

| 级别 | m、k、n 的范围（含端点） | 样例编号 |
| --- | --- | --- |
| 百级 | 100～999 | 100、101、102 |
| 千级 | 1000～9999 | 1000、1001、1002 |
| 万级 | 10000～19999 | 10000、10001、10002 |

每级依次包含随机阶数方阵、结果为高矩形（`m > n`）、结果为宽矩形（`m < n`）三类。后两类的 m、k、n 互不相同，且始终保持可相乘。

文件命名为 `A_100.bin / B_100.bin` 等。**后缀是样例编号，不代表实际阶数**；维度、形状、种子及文件名记录在输入目录的 `cases.csv` 中。相同种子、级别选择和尺寸范围可在 Windows、Linux 复现相同的尺寸安排；C++ 元素随机数独立播种，不保证复现相同元素。

| 用途 | Linux 参数 | 默认值 |
| --- | --- | --- |
| 生成程序相对路径 | `--generator` | `./generate` |
| 矩阵输出目录 | `--matrices-dir` | `matrices` |
| 维度种子 | `--seed` | 当前秒级时间 |
| 规模选择 | `--levels` | `all` |
| 随机值上下界 | `--min`、`--max` | `-1`、`1` |
| 预览 | `--dry-run` | 不启用 |
| C++ 成功返回码 | `--success-exit-code` | `0` |

规模可选 `all`、`hundreds`、`thousands`、`ten-thousands`。完整生成示例：

```bash
bash tasks/generate_matrices.sh --seed 42 --dry-run
bash tasks/generate_matrices.sh --seed 42
```

所有脚本路径参数相对于脚本所在的项目根目录解析，从其他工作目录启动也适用。单独运行 C++ 程序时，路径则相对于当前工作目录。

脚本会在执行前显示预期文件总字节数，并检查生成后的文件头和长度。已有同名矩阵或 `cases.csv` 时拒绝覆盖；需要另一次生成时指定新的输入目录。若要改变默认维度范围，可调整 Bash 的 `LOWER`、`UPPER`，每个区间至少包含三个不同的正整数。

## PBS 作业

在项目根目录运行 `make` 后，可以用 `bash tasks/<任务目录>/run.sh` 直接运行，用 `qsub tasks/<任务目录>/submit.pbs` 提交到 `workq`。也可以进入对应任务目录执行 `qsub submit.pbs`。四个作业都从项目根目录的 `matrices/` 读取输入，在 `results/` 下创建独立结果批次。

| 任务目录 | 默认配置 | PBS 单节点 CPU 数 |
| --- | --- | ---: |
| `serial_cal` | 串行计算并汇总可并行比例 | 1 |
| `omp_cal` | 12 个 OpenMP 线程 | 12 |
| `mpi_cal` | 12 个 MPI 进程，每进程 1 个计算线程 | 12 |
| `mpi_omp_cal` | 12 个 MPI 进程，每进程 12 个 OpenMP 线程 | 12 |

两个 MPI 作业都固定为 12 个进程，每个进程绑定到一个独立的物理核心。混合作业中同一进程的 12 个 OpenMP 线程共享该核心。PBS 申请的 12 个 CPU 槽位应对应 12 个可用物理核心。

```bash
qsub tasks/serial_cal/submit.pbs
qsub tasks/omp_cal/submit.pbs
qsub tasks/mpi_cal/submit.pbs
qsub -v MATRICES_DIR=matrices_demo tasks/mpi_omp_cal/submit.pbs
```

### 各阶段耗时

四个任务都在 `runs.csv` 中记录读入与尺寸校验、计算缓冲区分配、B 转置、纯乘法、结果写出、内存释放和总耗时，单位均为秒。OpenMP 和 MPI 的总耗时从读取 A、B 开始，覆盖矩阵缓冲区释放。串行源码在释放 A、B、C 之前结束计时。进程启动、参数解析和批处理脚本的结果校验均在计时区间之外。

MPI 和混合任务由 rank 0 记录读入、转置和写出耗时。分配、纯乘法及释放各自取所有 rank 的局部耗时最大值。数据打包和通信计入总耗时，`total_seconds` 以 rank 0 实测的完整流程时间为准。

`parallel_fraction` 是纯乘法耗时除以总耗时。`summary.csv` 记录每对矩阵的各阶段平均耗时，以及五次纯乘法总耗时除以五次流程总耗时所得的比例。

## 批量性能测试

测试脚本从输入目录扫描数字编号的 `A_<id>.bin`、`B_<id>.bin`，按编号排序并配对，不依赖 `cases.csv`。未编号的 `A.bin`、`B.bin` 或 `A_manual.bin`、`B_manual.bin` 不会自动纳入批量测试。

开始计算前，脚本验证所有配对是否完整、二进制文件头和长度是否合法、内维是否匹配。通过检查后，逐对执行：

1. 连续启动五次计算程序，每次独立读取输入并写出结果。
2. 分别保留五次运行日志，提取每一次内部耗时。
3. 检查结果 TXT 的尺寸、行列数量和数值格式。
4. 保留每对最后一次成功的 TXT；仅五次全部成功时计算平均值。

```bash
bash ./run_batch_calculation.sh --dry-run
bash ./run_batch_calculation.sh --modes serial --label serial
```

| 用途 | Linux 参数 | 默认值 |
| --- | --- | --- |
| 计算模式 | `--modes` | `serial,myomp,mympi` |
| 矩阵输入目录 | `--matrices-dir` | `matrices` |
| 结果父目录 | `--results-dir` | `results` |
| 实验标签 | `--label` | `default` |
| 仅检查运行计划 | `--dry-run` | 不启用 |
| C++ 成功返回码 | `--success-exit-code` | `0` |
| `myomp` 的线程数 | `--omp-threads` | `OMP_NUM_THREADS` 或 `1` |
| `mympi` 的进程数 | `--mpi-processes` | `1` |
| `mympi` 每进程的线程数 | `--mpi-threads` | 继承运行环境 |
| 每个 MPI 进程及其线程共享一个核心 | `--mpi-bind-core` | 由 `mpi_cal` 和 `mpi_omp_cal` 启用 |
| 阶段计时和纯乘法耗时占比 | `--profile` | 四个 PBS 任务均启用 |

标签允许英文字母、数字、下划线和连字符，不会改变线程数、进程数或算法实现。脚本遇到某次计算失败、结果无效、计时缺失或重复时，会记录失败并继续后续次数；失败项耗时留空，整批最终返回非零状态。五次未全部成功的矩阵对不填写平均值。

### 结果目录和统计字段

每次测试创建独立批次目录，不覆盖之前的实验：

```text
results/<时间戳>-<标签>-<唯一标识>/
├── runs.csv
├── summary.csv
└── <模式>/
    ├── C_100.txt
    └── logs/
        ├── case_100_run1.log
        └── ...
```

- `runs.csv` 包含 `label,mode,id,m,k,n,run,seconds,status,exit_code,log`，每次调用一行。
- `summary.csv` 包含 `label,mode,id,m,k,n,run1_seconds,...,run5_seconds,average_seconds,successful_runs,status,result`，每种模式的每对矩阵一行。

CSV 使用 UTF-8、逗号分隔，可在 Excel 中打开；耗时单位统一为秒。CSV 中的日志和结果路径相对于项目根目录。每次记录及时写入 `runs.csv`，每对五次完成后写入一行汇总；若作业中途结束，已完成的记录保留，不会自动恢复剩余次数。

### 计时范围

三种实现成功后输出一条内部耗时记录。

```text
Matrix multiplication completed in 0.123 seconds
```

- 各任务的 `seconds` 和 `average_seconds` 记录 B 转置与乘法的合计耗时。串行和 OpenMP 从 B 转置前开始计时，到乘法完成时结束。
- MPI 和 MPI + OpenMP 将 rank 0 的 B 转置耗时与各进程局部乘法耗时的最大值相加。
- `--profile` 会在相同的 CSV 结构中追加各阶段耗时。在同一批次对比三种实现时，可以运行 `bash run_batch_calculation.sh --profile`，通过 `mode` 列区分。

## 三种计算方式的实验组织

保留相同输入和编译优化级别，用不同标签保存批次。以串行平均耗时 T_serial 为基线，加速比为 T_serial / T_p，效率为加速比除以参与的线程数或进程数。

### 串行和 OpenMP

```bash
bash ./run_batch_calculation.sh --modes serial --label serial
bash ./run_batch_calculation.sh --modes myomp --omp-threads 12 --label openmp12
```

### MPI

rank 0 读取输入并向各进程分发各自的 A 行块。各进程用收到的 B 转置矩阵计算对应 C 行块，由 rank 0 回收和写出。

```bash
make mympi
mpiexec -n 4 ./mympi --pathA matrices/A_100.bin --pathB matrices/B_100.bin
bash ./run_batch_calculation.sh --modes mympi --mpi-processes 4 --label mpi4
```

`mympi` 模式按 `--mpi-processes` 指定的进程数使用 `mpiexec -n` 启动。用 `OMP_NUM_THREADS` 设置每个进程的 OpenMP 线程数。进程数和线程数应与调度器分配的资源相符。

## 文件格式

### 输入矩阵 `.bin`

按当前 Windows/Linux 常见 x86_64 平台的表示方式：

| 内容 | 类型 | 长度 |
| --- | --- | --- |
| 行数 H | `int32` | 4 字节 |
| 列数 W | `int32` | 4 字节 |
| H×W 个逐行元素 | `float32` | 4×H×W 字节 |

每份文件总长度为 `8 + 4×H×W` 字节。C++ 写入使用本机字节序，没有额外的跨架构转换；批量脚本面向常见的小端平台。不要把 TXT 结果重命名成 `.bin` 作为输入。

### 结果矩阵 `.txt`

第一行为行数，第二行为列数，随后每行一个矩阵行，元素以空格分隔。例如：

```text
2
3
1 2 3
4 5 6
```

输出使用 C++ 流的默认浮点格式，不是无损的二进制存储；做数值正确性比较时应使用适当的浮点误差容限。

## 使用注意事项

- 万级矩阵的输入、TXT 输出和五次计算都可能耗费较多空间与时间，先预览容量并从小规模验证开始。服务器上按调度系统分配的资源运行，作业时限应覆盖读写、校验和整批计算。
- 比较性能时固定输入和编译版本，记录线程数、进程数及节点配置；在正式测试期间避免重新编译正在使用的程序。
- 终端进度条默认仅在 stderr 连接终端时显示。`CALMAT_PROGRESS=0` 可关闭，`CALMAT_PROGRESS=1` 可强制开启；批量测试脚本会关闭进度条并保存其他程序输出。

## 许可证

仓库包含 GNU General Public License 第 3 版许可证文本，详见 [LICENSE](LICENSE)。
