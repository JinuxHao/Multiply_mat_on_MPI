#!/usr/bin/env bash
set -euo pipefail

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
exec bash "$project_dir/run_batch_calculation.sh" --label mpi_omp "$@" \
    --modes mympi --mpi-processes 12 --mpi-threads 12 --mpi-bind-core --profile
