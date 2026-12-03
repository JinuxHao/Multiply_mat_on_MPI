// 在项目根目录编译：g++ -O2 -std=c++17 -pthread Analyze/profile_serial.cpp myMat.cpp -o profile_serial
// 可从项目根目录或 Analyze 目录运行，结果写入 Analyze/output。
#include "../myMat.h"

#include <chrono>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>

using namespace std;

static void MultiplyMat(const Mat* left, const Mat* rightT, Mat* result)
{
    for (int i = 0; i < left->H; ++i) {
        for (int j = 0; j < rightT->H; ++j) {
            float sum = 0.0f;
            for (int k = 0; k < left->W; ++k)
                sum += left->data[i][k] * rightT->data[j][k];
            result->data[i][j] = sum;
        }
    }
}

int main()
{
    namespace fs = std::filesystem;
    const fs::path analyzeDir = fs::current_path().filename() == "Analyze" ? "." : "Analyze";
    const fs::path outputDir = analyzeDir / "output";
    fs::create_directories(outputDir);

    const fs::path outputPath = outputDir / "serial_profile.csv";
    ofstream output(outputPath);
    if (!output) {
        cerr << "error: failed to open " << outputPath << '\n';
        return 1;
    }

    // 与报告中的热点分析使用相同的尺寸，每组重复三次。
    const int cases[][3] = {{357, 775, 642}, {682, 682, 682}, {1300, 1180, 1500}};
    const int repeats = 3;
    using Clock = chrono::steady_clock;
    using Milliseconds = chrono::duration<double, milli>;

    output << "m,k,n,transpose_ms,multiply_ms,multiply_percent\n";
    output << fixed << setprecision(4);
    for (const auto& dims : cases) {
        const int m = dims[0], k = dims[1], n = dims[2];
        Mat left = GenMat(m, k, -1.0f, 1.0f);
        Mat right = GenMat(k, n, -1.0f, 1.0f);
        Mat result;
        double transposeMs = 0.0, multiplyMs = 0.0;
        bool completed = false;

        if (left.data && right.data && AllocMat(&result, m, n)) {
            int run = 0;
            for (; run < repeats; ++run) {
                const auto start = Clock::now();
                Mat rightT = Transpose(&right);
                const auto afterTranspose = Clock::now();
                if (!rightT.data)
                    break;

                MultiplyMat(&left, &rightT, &result);
                const auto end = Clock::now();

                transposeMs += Milliseconds(afterTranspose - start).count();
                multiplyMs += Milliseconds(end - afterTranspose).count();
                ReleaseMat(&rightT);
            }
            completed = run == repeats;
        }

        ReleaseMat(&left);
        ReleaseMat(&right);
        ReleaseMat(&result);
        if (!completed)
            return 1;

        output << m << ',' << k << ',' << n << ','
               << transposeMs / repeats << ',' << multiplyMs / repeats << ','
               << 100.0 * multiplyMs / (transposeMs + multiplyMs) << '\n';
    }

    output.close();
    return output ? 0 : 1;
}
