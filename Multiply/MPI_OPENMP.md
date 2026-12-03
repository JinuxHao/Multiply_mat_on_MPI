# MPI + OpenMP 混合并行

`Multiply_mpi.cpp` 先由 MPI 将 A 按行分配给各进程，再由 OpenMP
将本进程的行分配给线程。B 的转置在各进程中共享只读，每个 C 元素只由
一个线程写入。所有 MPI 调用都在 OpenMP 并行区域外，由主线程执行；
初始化请求 `MPI_THREAD_FUNNELED`，并检查运行库是否支持。

各进程在输入数据就绪后测量局部乘法耗时。rank 0 将局部乘法耗时的最大值与 B 的转置耗时相加，作为原有的乘法计时输出。
rank 0 同时输出一条 `MPI_PROFILE_SECONDS` 记录，依次包含读入、分配、转置、纯乘法、写出、释放和总耗时。
MPI 总耗时覆盖数据打包、分发、广播、C 回收和结果写出。rank 0 还会输出各进程实际 OpenMP 线程数的最小值和最大值。
未分到矩阵行的进程将乘法耗时记为 0，线程数记为 1。

## Visual Studio：需要手动启用 OpenMP

1. 选择 **Multiply_mpi** 项目 → 属性。
2. 选择 **所有配置**、**x64**。
3. **配置属性 → C/C++ → 语言 → OpenMP 支持**，设为 **是 (/openmp)**。
4. 应用设置后，选择 **Release | x64** 重新生成。

现有 x64 工程已配置 MS-MPI 的头文件目录、库目录和 `msmpi.lib`，无需
因本次混合并行再添加 MPI 库。源码使用兼容 MSVC `/openmp` 的循环指令。
如果没有启用 OpenMP，源码会给出明确的编译错误，避免误跑成单线程版本。

在项目根目录的 PowerShell 中执行（可执行文件路径以实际输出位置为准）：

```powershell
$env:OMP_NUM_THREADS = '4'
$env:OMP_DYNAMIC = 'FALSE'
mpiexec -n 2 .\Multiply\Multiply_mpi\x64\Release\Multiply_mpi.exe --pathA .\matrices\A_100.bin --pathB .\matrices\B_100.bin --pathC .\results\C_hybrid.txt
```

此例使用 2 个 MPI 进程，每进程请求 4 个 OpenMP 线程，共请求 8 个计算线程。
使用环境变量控制线程数，不需要增加命令行参数。

## Linux：Makefile 已启用 MPI + OpenMP

当前 MPI 目标名是 `mympi`。Makefile 已在下面两处启用 OpenMP：

```make
mympi: $(MPI_OBJ) $(COMMON_OBJ)
	$(MPICXX) $(LDFLAGS) $(OPENMP_FLAGS) $(THREAD_FLAGS) $^ $(LDLIBS) -o "$@"

$(MPI_OBJ): private COMPILE_CXX = $(MPICXX)
$(MPI_OBJ): private VARIANT_FLAGS := $(OPENMP_FLAGS)
```

保留原有通用编译规则；命令行开头必须是 Tab。`OPENMP_FLAGS` 默认值
为 `-fopenmp`，上面两处分别确保 MPI 源文件编译及最终链接启用 OpenMP。
首次使用更新后的 Makefile 时，强制重新生成 MPI 对象及可执行文件：

```bash
make -B mympi
export OMP_NUM_THREADS=4
export OMP_DYNAMIC=FALSE
mpiexec -n 2 ./mympi --pathA matrices/A_100.bin --pathB matrices/B_100.bin --pathC results/C_hybrid.txt
```

之后可使用 `make mympi` 增量编译，也可以用下列命令直接编译：

```bash
mpicxx -O2 -std=c++11 -Wall -Wextra -fopenmp -pthread Multiply/Multiply_mpi.cpp myMat.cpp -o mympi
```

现有 `run.sh` 的 `--omp-threads` 只作用于 `myomp` 模式。测试混合版本时，
应显式设置环境变量，让 MPI 启动器继承：

```bash
OMP_NUM_THREADS=4 OMP_DYNAMIC=FALSE bash ./run.sh --modes mympi --mpi-processes 2 --label mpi2_omp4
```

## 资源分配

每节点的 MPI 进程数乘以每进程 OpenMP 线程数，应不超过分配给该节点的
CPU 核数。MPI 启动器或作业调度器的进程绑定也应给每个进程分配足够的
CPU，避免把同一进程的所有线程限制在单核；具体选项取决于所用 MPI 和集群。
多节点运行时，确保各节点上的进程都收到相同的 OpenMP 环境设置。

当每进程分到的行数少于线程数时，部分线程没有计算任务；可适当减少
进程数或线程数。比较纯 MPI 时设置 `OMP_NUM_THREADS=1`，比较混合并行时
使用相同输入与 Release/优化编译，并保持总 CPU 资源一致。

参考：[MPI 线程支持级别](https://learn.microsoft.com/en-us/message-passing-interface/mpi-init-thread-function)、
[MSVC OpenMP 编译选项](https://learn.microsoft.com/en-us/cpp/build/reference/openmp-enable-openmp-2-0-support)。
