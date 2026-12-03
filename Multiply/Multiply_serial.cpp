#include "../myMat.h"
#include "args_parser.h"

#include <chrono>
#include <cstring>
#include <iomanip>
#include <iostream>
#include <limits>

using namespace std;

static void Usage(const char* program)
{
    cout << "Usage: " << program << " --pathA <matrix_a> --pathB <matrix_b> [--pathC <output_file>]\n"
        << "       " << program << " -h|--help\n"
        << "Reads binary A and B and writes a text result (default: C.txt).\n"
        << "Computes the product in one thread.\n"
        << "Example: " << program
        << " --pathA matrices/A_101.bin --pathB matrices/B_101.bin --pathC results/C_101.txt\n";
}

static void cleanup(Mat* left, Mat* right, Mat* result);

static void MultiplyMat(const Mat* left, const Mat* rightT, Mat* result);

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
    if (!ReadMat(pathA, &left) || !ReadMat(pathB, &right)) {
        cleanup(&left, &right, &result);
        return 1;
    }
    if (left.W != right.H) {
        cerr << "error: incompatible matrix dimensions " << left.H << 'x' << left.W
             << " and " << right.H << 'x' << right.W << '\n';
        cleanup(&left, &right, &result);
        return 1;
    }
    const auto afterRead = Clock::now();

    if (!AllocMat(&result, left.H, right.W)) {
        cleanup(&left, &right, &result);
        return 1;
    }
    const auto afterAllocation = Clock::now();

    Mat rightT = Transpose(&right);
    if (rightT.data == nullptr) {
        cleanup(&left, &right, &result);
        return 1;
    }
    
    const auto afterTranspose = Clock::now();

    MultiplyMat(&left, &rightT, &result);
    const auto afterMultiply = Clock::now();
    ReleaseMat(&rightT);
    const auto beforeWrite = Clock::now();
    const bool written = Write_to_txt(pathC, result);
    const auto afterWrite = Clock::now();
    const auto finish = Clock::now();

    const double readSeconds = Seconds(afterRead - start).count();
    const double allocationSeconds = Seconds(afterAllocation - afterRead).count();
    const double transposeSeconds = Seconds(afterTranspose - afterAllocation).count();
    const double multiplySeconds = Seconds(afterMultiply - afterTranspose).count();
    const double writeSeconds = Seconds(afterWrite - beforeWrite).count();
    const double cleanupSeconds = Seconds((beforeWrite - afterMultiply) + (finish - afterWrite)).count();
    const double totalSeconds = Seconds(finish - start).count();

    cout << setprecision(numeric_limits<double>::max_digits10)
         << "Matrix reading completed in " << readSeconds << " seconds\n"
         << "Matrix allocation completed in " << allocationSeconds << " seconds\n"
         << "Matrix transpose completed in " << transposeSeconds << " seconds\n"
         << "Matrix multiplication completed in " << Seconds(afterMultiply - afterAllocation).count() << " seconds\n";
    if (!written)
        return 1;

    // 字段顺序与批处理脚本中的串行计时列一致。
    cout << "SERIAL_PROFILE_SECONDS," << readSeconds << ',' << allocationSeconds << ','
         << transposeSeconds << ',' << multiplySeconds << ',' << writeSeconds << ','
         << cleanupSeconds << ',' << totalSeconds << '\n';
	
    cleanup(&left, &right, &result);
    return 0;
}

void cleanup(Mat* left, Mat* right, Mat* result)
{
    ReleaseMat(left);
    ReleaseMat(right);
    ReleaseMat(result);
}

static void MultiplyMat(const Mat* left, const Mat* rightT, Mat* result)
{
    // 右矩阵已转置。每一行可独立计算。
    for (int i = 0; i < left->H; ++i) {
        for (int j = 0; j < rightT->H; ++j) {
            float sum = 0.0f;
            for (int k = 0; k < left->W; ++k)
                sum += left->data[i][k] * rightT->data[j][k];
            result->data[i][j] = sum;
        }
    }

	// 不进行转置测试，这里rightT实际上是right
	//for (int i = 0; i < left->H; ++i) {
	//	for (int j = 0; j < rightT->W; ++j) {
	//		float sum = 0.0f;
	//		for (int k = 0; k < left->W; ++k)
	//			sum += left->data[i][k] * rightT->data[k][j];
	//		result->data[i][j] = sum;
	//	}
	//}
}
