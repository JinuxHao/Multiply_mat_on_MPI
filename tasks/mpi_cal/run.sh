#!/usr/bin/env bash
set -euo pipefail

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
exec bash "$project_dir/run_batch_calculation.sh" --label mpi "$@" \
    --modes mympi --mpi-processes 12 --mpi-threads 1 --mpi-bind-core --profile
