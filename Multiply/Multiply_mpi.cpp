#include "../myMat.h"
#include "args_parser.h"

#include <mpi.h>
#include <omp.h>

#include <algorithm>
#include <exception>
#include <iomanip>
#include <cstring>
#include <iostream>
#include <limits>
#include <vector>

using namespace std;

static void Usage(const char* program)
{
    cout << "Usage: mpiexec -n <processes> " << program << " --pathA <matrix_a>"
        << " --pathB <matrix_b> [--pathC <output_file>]\n"
        << "       mpiexec -n 1 " << program << " -h|--help\n"
        << "Rank 0 reads binary A and B and writes a text result (default: C.txt).\n"
        << "Set OMP_NUM_THREADS to control OpenMP threads in each MPI process.\n"
        << "Example: mpiexec -n 4 " << program
        << " --pathA matrices/A_101.bin --pathB matrices/B_101.bin --pathC results/C_101.txt\n";
}

int main(int argc, char* argv[])
{
    //每个 MPI 进程内使用 OpenMP；所有 MPI 调用都由初始化 MPI 的主线程执行。
    int provided = MPI_THREAD_SINGLE;
    if (MPI_Init_thread(&argc, &argv, MPI_THREAD_FUNNELED, &provided) != MPI_SUCCESS) {
        cerr << "error: failed to initialize MPI with thread support\n";
        return 1;
    }

    int rank, size;
    MPI_Comm_rank(MPI_COMM_WORLD, &rank);
    MPI_Comm_size(MPI_COMM_WORLD, &size);
    if (provided < MPI_THREAD_FUNNELED) {
        if (rank == 0)
            cerr << "error: MPI runtime does not provide MPI_THREAD_FUNNELED support\n";
        MPI_Abort(MPI_COMM_WORLD, 1);
        return 1;
    }
    int inputStatus = 0; // 0: 未就绪，1: 就绪，2: 帮助

    // 由 0 号进程解析参数、读入矩阵并验证维度。
    const char* pathC = nullptr;
    Mat left, right;
    double start = 0.0;
    double readSeconds = 0.0;

    if (rank == 0) {
        const char* pathA = nullptr;
        const char* pathB = nullptr;
        if (argc == 2 && (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0)) {
            Usage(argv[0]);
            inputStatus = 2;
        } else if (!Parse_arg(argc, argv, &pathA, &pathB, &pathC)) {
            Usage(argv[0]);
        } else {
            start = MPI_Wtime();
            if (ReadMat(pathA, &left) && ReadMat(pathB, &right)) {
                if (left.W != right.H)
                    cerr << "error: incompatible matrix dimensions " << left.H << 'x' << left.W
                         << " and " << right.H << 'x' << right.W << '\n';
                else
                    inputStatus = 1;
            }
            readSeconds = MPI_Wtime() - start;
        }
    }

    // 同步输入状态，确保所有进程一起继续或退出。
    MPI_Bcast(&inputStatus, 1, MPI_INT, 0, MPI_COMM_WORLD);
    if (inputStatus != 1) {
        ReleaseMat(&left);
        ReleaseMat(&right);
        MPI_Finalize();
        return inputStatus == 2 ? 0 : 1;
    }

    int dims[3] = { left.H, left.W, right.W };
    // 广播矩阵维度，让每个进程知道 A、B 和 C 的形状。
    MPI_Bcast(dims, 3, MPI_INT, 0, MPI_COMM_WORLD);
    const int rows = dims[0], inner = dims[1], cols = dims[2];
    const int maxCount = (numeric_limits<int>::max)();
    if (rows > maxCount / inner || rows > maxCount / cols || inner > maxCount / cols) {
        if (rank == 0)
            cerr << "error: matrix size exceeds the MPI element count limit\n";
        ReleaseMat(&left);
        ReleaseMat(&right);
        MPI_Finalize();
        return 1;
    }

    const int base = rows / size, remainder = rows % size;
    const int localRows = base + (rank < remainder ? 1 : 0);
    int localThreads = 1;
    int status = 0;

    enum WorkerStage { Allocation, Multiplication, Cleanup, WorkerStageCount };
    double localSeconds[WorkerStageCount] = {};
    double transposeSeconds = 0.0;
    double writeSeconds = 0.0;
    double cleanupStart;
    {
        vector<int> aCounts, aOffsets, cCounts, cOffsets;
        vector<float> packedA, localA, Bt, localC, gatheredC;
        vector<float*> resultRows;

        int localFailure = 0;
        try {
            double allocationStart = MPI_Wtime();
            // 无分配行的进程仍向 MPI 传入有效缓冲区。
            localA.resize(max(1, localRows * inner));
            localC.resize(max(1, localRows * cols));
            if (rank == 0) {
                aCounts.resize(size);
                aOffsets.resize(size);
                cCounts.resize(size);
                cOffsets.resize(size);
                for (int process = 0, first = 0; process < size; ++process) {
                    const int count = base + (process < remainder ? 1 : 0);
                    aCounts[process] = count * inner;
                    aOffsets[process] = first * inner;
                    cCounts[process] = count * cols;
                    cOffsets[process] = first * cols;
                    first += count;
                }
                packedA.resize(rows * inner);
            }
            localSeconds[Allocation] += MPI_Wtime() - allocationStart;

            if (rank == 0) {
                // Mat 的每行独立分配，MPI 发送前将 A 打包为连续数据。
                for (int i = 0; i < rows; ++i)
                    copy_n(left.data[i], inner, packedA.data() + i * inner);

                const double releaseStart = MPI_Wtime();
                ReleaseMat(&left);
                localSeconds[Cleanup] += MPI_Wtime() - releaseStart;
            }

            allocationStart = MPI_Wtime();
            Bt.resize(inner * cols);
            localSeconds[Allocation] += MPI_Wtime() - allocationStart;
            if (rank == 0) {
                const double transposeStart = MPI_Wtime();
                Mat rightT = Transpose(&right);
                transposeSeconds = MPI_Wtime() - transposeStart;
                if (rightT.data == nullptr) {
                    localFailure = 1;
                } else {
                    for (int i = 0; i < cols; ++i)
                        copy_n(rightT.data[i], inner, Bt.data() + i * inner);
                }

                const double releaseStart = MPI_Wtime();
                ReleaseMat(&rightT);
                ReleaseMat(&right);
                localSeconds[Cleanup] += MPI_Wtime() - releaseStart;

                if (!localFailure) {
                    allocationStart = MPI_Wtime();
                    gatheredC.resize(rows * cols);
                    resultRows.resize(rows);
                    for (int i = 0; i < rows; ++i)
                        resultRows[i] = gatheredC.data() + i * cols;
                    localSeconds[Allocation] += MPI_Wtime() - allocationStart;
                }
            }
        } catch (const exception& error) {
            cerr << "error: rank " << rank << " failed to prepare matrix buffers: " << error.what() << '\n';
            localFailure = 1;
        }

        // 任一进程准备失败时，一起跳过数据分发、计算和写出。
        MPI_Allreduce(&localFailure, &status, 1, MPI_INT, MPI_MAX, MPI_COMM_WORLD);
        if (status == 0) {
            MPI_Scatterv(packedA.data(), aCounts.data(), aOffsets.data(), MPI_FLOAT,
                         localA.data(), localRows * inner, MPI_FLOAT, 0, MPI_COMM_WORLD);
            if (rank == 0) {
                const double releaseStart = MPI_Wtime();
                vector<float>().swap(packedA);
                localSeconds[Cleanup] += MPI_Wtime() - releaseStart;
            }
            MPI_Bcast(Bt.data(), inner * cols, MPI_FLOAT, 0, MPI_COMM_WORLD);

            if (localRows > 0) {
                const float* a = localA.data();
                const float* bt = Bt.data();
                float* c = localC.data();

                const double multiplyStart = MPI_Wtime();
#pragma omp parallel default(none) shared(localThreads) firstprivate(a, bt, c, localRows, inner, cols)
                {
#pragma omp master
                    {
                        localThreads = omp_get_num_threads();
                    }
#pragma omp for
                    for (int i = 0; i < localRows; ++i) {
                        const float* aRow = a + i * inner;
                        float* cRow = c + i * cols;
                        for (int j = 0; j < cols; ++j) {
                            const float* bRow = bt + j * inner;
                            float sum = 0.0f;
                            for (int k = 0; k < inner; ++k)
                                sum += aRow[k] * bRow[k];
                            cRow[j] = sum;
                        }
                    }
                }
                localSeconds[Multiplication] = MPI_Wtime() - multiplyStart;
            }

            MPI_Gatherv(localC.data(), localRows * cols, MPI_FLOAT,
                        gatheredC.data(), cCounts.data(), cOffsets.data(), MPI_FLOAT, 0, MPI_COMM_WORLD);
            if (rank == 0) {
                Mat result;
                result.H = rows;
                result.W = cols;
                result.data = resultRows.data();

                const double writeStart = MPI_Wtime();
                const bool written = Write_to_txt(pathC, result);
                writeSeconds = MPI_Wtime() - writeStart;
                status = written ? 0 : 1;
            }
        }
        cleanupStart = MPI_Wtime();
    } // 各进程释放其计算缓冲区。
    ReleaseMat(&left);
    ReleaseMat(&right);
    localSeconds[Cleanup] += MPI_Wtime() - cleanupStart;

    // 每项取各进程局部耗时的最大值。归约在释放缓冲区后执行。
    double maxSeconds[WorkerStageCount] = {};
    MPI_Reduce(localSeconds, maxSeconds, WorkerStageCount, MPI_DOUBLE, MPI_MAX, 0, MPI_COMM_WORLD);
    const double totalSeconds = rank == 0 ? MPI_Wtime() - start : 0.0;

    MPI_Bcast(&status, 1, MPI_INT, 0, MPI_COMM_WORLD);
    if (status == 0) {
        int minThreads = 0, maxThreads = 0;
        MPI_Reduce(&localThreads, &minThreads, 1, MPI_INT, MPI_MIN, 0, MPI_COMM_WORLD);
        MPI_Reduce(&localThreads, &maxThreads, 1, MPI_INT, MPI_MAX, 0, MPI_COMM_WORLD);

        if (rank == 0) {
            cout << setprecision(numeric_limits<double>::max_digits10)
                 << "MPI processes: " << size << '\n'
                 << "Matrix A: " << rows << 'x' << inner << ", Matrix B: " << inner << 'x' << cols
                 << ", Matrix C: " << rows << 'x' << cols << '\n'
                 << "OpenMP threads per MPI process (min/max): " << minThreads << '/' << maxThreads << '\n'
                 << "Matrix reading completed in " << readSeconds << " seconds\n"
                 << "Matrix allocation completed in " << maxSeconds[Allocation] << " seconds\n"
                 << "Matrix transpose completed in " << transposeSeconds << " seconds\n"
                 << "Matrix multiplication completed in " << transposeSeconds + maxSeconds[Multiplication]
                 << " seconds\n"
                 << "MPI_PROFILE_SECONDS," << readSeconds << ',' << maxSeconds[Allocation] << ','
                 << transposeSeconds << ',' << maxSeconds[Multiplication] << ',' << writeSeconds << ','
                 << maxSeconds[Cleanup] << ',' << totalSeconds << '\n';
        }
    }

    MPI_Finalize();
    return status;
}
