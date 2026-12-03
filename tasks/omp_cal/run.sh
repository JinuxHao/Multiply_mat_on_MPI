#!/usr/bin/env bash
set -euo pipefail

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
threads=${OMP_NUM_THREADS:-12}
exec bash "$project_dir/run_batch_calculation.sh" --label openmp \
    --omp-threads "$threads" "$@" --modes myomp --profile
