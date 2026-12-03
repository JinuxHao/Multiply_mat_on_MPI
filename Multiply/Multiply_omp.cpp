#include "../myMat.h"
#include "args_parser.h"

#include <chrono>
#include <cstring>
#include <iomanip>
#include <iostream>
#include <limits>
#include <omp.h>

using namespace std;

static void Usage(const char* program)
{
    cout << "Usage: " << program << " --pathA <matrix_a> --pathB <matrix_b> [--pathC <output_file>]\n"
        << "       " << program << " -h|--help\n"
        << "Reads binary A and B and writes a text result (default: C.txt).\n"
        << "Set OMP_NUM_THREADS to control the OpenMP thread count.\n"
        << "Example: " << program
        << " --pathA matrices/A_101.bin --pathB matrices/B_101.bin --pathC results/C_101.txt\n";
}

static int MultiplyMat(const Mat* left, const Mat* rightT, Mat* result)
{
    // 右矩阵已转置。每一行可独立计算。
    int threads = 1;
    #pragma omp parallel for
    for (int i = 0; i < left->H; ++i) {
        if (i == 0)
            threads = omp_get_num_threads();
        for (int j = 0; j < rightT->H; ++j) {
            float sum = 0.0f;
            for (int k = 0; k < left->W; ++k)
                sum += left->data[i][k] * rightT->data[j][k];
            result->data[i][j] = sum;
        }
    }
    return threads;
}

int main(int argc, char* argv[])
{
    if (argc == 2 && (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0)) {
        Usage(argv[0]);
        return 0;
    }

    const char* pathA = nullptr;
    const char* pathB = nullptr;
    const char* pathC = nullptr;
    if (!Parse_arg(argc, argv, &pathA, &pathB, &pathC)) {
        Usage(argv[0]);
        return 1;
    }

    using Clock = chrono::steady_clock;
    using Seconds = chrono::duration<double>;
    Mat left, right, result;

    const auto start = Clock::now();
    {
        if (!ReadMat(pathA, &left) || !ReadMat(pathB, &right))
            goto cleanup;
        if (left.W != right.H) {
            cerr << "error: incompatible matrix dimensions " << left.H << 'x' << left.W
                 << " and " << right.H << 'x' << right.W << '\n';
            goto cleanup;
        }
        const auto afterRead = Clock::now();

        if (!AllocMat(&result, left.H, right.W))
            goto cleanup;
        const auto afterAllocation = Clock::now();

        Mat rightT = Transpose(&right);
        if (rightT.data == nullptr)
            goto cleanup;
        const auto afterTranspose = Clock::now();

        const int threads = MultiplyMat(&left, &rightT, &result);
        const auto afterMultiply = Clock::now();

        ReleaseMat(&rightT);
        const auto beforeWrite = Clock::now();
        const bool written = Write_to_txt(pathC, result);
        const auto afterWrite = Clock::now();
        ReleaseMat(&left);
        ReleaseMat(&right);
        ReleaseMat(&result);
        const auto finish = Clock::now();
        if (!written)
            return 1;

        const double readSeconds = Seconds(afterRead - start).count();
        const double allocationSeconds = Seconds(afterAllocation - afterRead).count();
        const double transposeSeconds = Seconds(afterTranspose - afterAllocation).count();
        const double multiplySeconds = Seconds(afterMultiply - afterTranspose).count();
        const double writeSeconds = Seconds(afterWrite - beforeWrite).count();
        const double cleanupSeconds = Seconds((beforeWrite - afterMultiply) + (finish - afterWrite)).count();
        const double totalSeconds = Seconds(finish - start).count();

        cout << setprecision(numeric_limits<double>::max_digits10)
             << "Using " << threads << " threads for multiplication.\n"
             << "Matrix reading completed in " << readSeconds << " seconds\n"
             << "Matrix allocation completed in " << allocationSeconds << " seconds\n"
             << "Matrix transpose completed in " << transposeSeconds << " seconds\n"
             << "Matrix multiplication completed in " << transposeSeconds + multiplySeconds << " seconds\n"
             << "OMP_PROFILE_SECONDS," << readSeconds << ',' << allocationSeconds << ','
             << transposeSeconds << ',' << multiplySeconds << ',' << writeSeconds << ','
             << cleanupSeconds << ',' << totalSeconds << '\n';
        return 0;
    }

cleanup:
    ReleaseMat(&left);
    ReleaseMat(&right);
    ReleaseMat(&result);
    return 1;
}
