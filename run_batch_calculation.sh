#!/usr/bin/env bash
# Bash 4+, GNU/Linux; no Python or Excel dependency.
set -euo pipefail
export LC_ALL=C
export CALMAT_PROGRESS=0
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
mode_list=serial,myomp,mympi
omp_threads=${OMP_NUM_THREADS:-1}
mpi_processes=1
mpi_threads=''
mpi_bind_core=0
matrices_dir=${MATRICES_DIR:-matrices}
results_dir=${RESULTS_DIR:-results}
label=default
success_code=0
dry_run=0
profile=0
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
relative() { [[ -n $1 && $1 != /* && $1 != *:* ]] || die "Use a project-relative path: $1"; }
csv_row() {
    local field separator=''
    for field in "$@"; do field=${field//\"/\"\"}; printf '%s"%s"' "$separator" "$field"; separator=,; done
    printf '\r\n'
}
while (($#)); do
    case "$1" in
        --modes|--omp-threads|--mpi-processes|--mpi-threads|--matrices-dir|--results-dir|--label|--success-exit-code)
            (($# >= 2)) || die "Missing value for $1"
            case "$1" in
                --modes) mode_list=$2 ;;
                --omp-threads) omp_threads=$2 ;;
                --mpi-processes) mpi_processes=$2 ;;
                --mpi-threads) mpi_threads=$2 ;;
                --matrices-dir) matrices_dir=$2 ;;
                --results-dir) results_dir=$2 ;;
                --label) label=$2 ;;
                --success-exit-code) success_code=$2 ;;
            esac
            shift 2 ;;
        --dry-run) dry_run=1; shift ;;
        --profile) profile=1; shift ;;
        --mpi-bind-core) mpi_bind_core=1; shift ;;
        -h|--help)
            cat <<'HELP'
Usage: bash run_batch_calculation.sh [options]
  --modes LIST           Comma-separated modes (default: serial,myomp,mympi)
  --omp-threads N        OpenMP threads (default: OMP_NUM_THREADS or 1)
  --mpi-processes N      MPI ranks, launched with mpiexec -n (default: 1)
  --mpi-threads N        OpenMP threads per MPI rank (default: inherit environment)
  --mpi-bind-core        Place each MPI rank and its threads on one core
  --matrices-dir DIR     Relative input directory (default: MATRICES_DIR or matrices)
  --results-dir DIR      Relative results parent (default: RESULTS_DIR or results)
  --label NAME           Test label: letters, digits, underscores or hyphens
  --success-exit-code N  Expected C++ exit code (default: 0)
  --dry-run              Validate pairs and display the commands
  --profile              Add stage timings and multiply-only / total ratio for each mode
Each selected mode runs five times per pair. The CSV files contain a mode column.
HELP
            exit 0 ;;
        *) die "Unknown option: $1" ;;
    esac
done

[[ $mode_list =~ ^(serial|myomp|mympi)(,(serial|myomp|mympi))*$ ]] ||
    die '--modes must be a comma-separated list of serial,myomp,mympi'
IFS=, read -r -a modes <<< "$mode_list"
declare -A selected=()
for mode in "${modes[@]}"; do
    [[ -z ${selected[$mode]+found} ]] || die "Duplicate mode: $mode"
    selected[$mode]=1
    [[ -f ./$mode && -x ./$mode ]] || die "Missing executable: ./$mode (run make $mode)"
done
if [[ -n ${selected[myomp]+found} ]]; then
    [[ $omp_threads =~ ^[1-9][0-9]{0,9}$ ]] && ((omp_threads <= 2147483647)) ||
        die '--omp-threads must be an integer from 1 to 2147483647'
fi
if [[ -n ${selected[mympi]+found} ]]; then
    [[ $mpi_processes =~ ^[1-9][0-9]{0,9}$ ]] && ((mpi_processes <= 2147483647)) ||
        die '--mpi-processes must be an integer from 1 to 2147483647'
    command -v mpiexec >/dev/null || die 'Missing MPI launcher: mpiexec'
    if [[ -n $mpi_threads ]]; then
        [[ $mpi_threads =~ ^[1-9][0-9]{0,9}$ ]] && ((mpi_threads <= 2147483647)) ||
            die '--mpi-threads must be an integer from 1 to 2147483647'
    fi
fi

relative "$matrices_dir"; relative "$results_dir"
[[ $label =~ ^[A-Za-z0-9_-]+$ ]] || die 'Invalid label'
[[ $success_code =~ ^(0|[1-9][0-9]{0,2})$ ]] && ((success_code <= 255)) || die 'Exit code must be 0..255'
[[ -d $matrices_dir ]] || die "Missing input directory: $matrices_dir"
for utility in od wc sort awk date mktemp mkdir mv rm; do command -v "$utility" >/dev/null || die "Missing utility: $utility"; done
declare -A a_files=() b_files=()
for file in "$matrices_dir"/[AB]_*.bin; do
    [[ -f $file ]] || continue
    name=${file##*/}
    if [[ $name =~ ^([AB])_([0-9]+)\.bin$ ]]; then
        side=${BASH_REMATCH[1]}; id=${BASH_REMATCH[2]}
        if [[ $side == A ]]; then a_files["$id"]=$file; else b_files["$id"]=$file; fi
    fi
done
mapfile -t ids < <(printf '%s\n' "${!a_files[@]}" "${!b_files[@]}" | sort -u | sort -n)
[[ ${#ids[@]} -gt 0 && -n ${ids[0]} ]] || die "No A_<id>.bin / B_<id>.bin files in $matrices_dir"
read_matrix() {
    local file=$1 size elements
    size=$(wc -c < "$file")
    ((size >= 8)) || die "Truncated matrix header: $file"
    read -r height width < <(od -An -N8 -tu4 "$file")
    ((height > 0 && width > 0 && height <= 2147483647 && width <= 2147483647)) || die "Invalid dimensions: $file"
    # Division avoids overflowing int64 on malformed gigantic dimensions.
    elements=$(((size-8)/4))
    (((size-8)%4 == 0 && elements%height == 0 && elements/height == width)) || die "Incorrect matrix length: $file"
}
rows=() inner=() cols=()
for id in "${ids[@]}"; do
    [[ -n ${a_files[$id]+found} && -n ${b_files[$id]+found} ]] || die "Missing A/B partner for case $id"
    read_matrix "${a_files[$id]}"; m=$height; k=$width
    read_matrix "${b_files[$id]}"; n=$width
    ((height == k)) || die "Incompatible dimensions for case $id"
    rows+=("$m"); inner+=("$k"); cols+=("$n")
done
printf 'Modes: %s; pairs: %s; repeats per mode: 5; label: %s\n' "$mode_list" "${#ids[@]}" "$label"
if ((!dry_run)); then
    mkdir -p -- "$results_dir"
    session=$(mktemp -d "$results_dir/$(date +%Y%m%d-%H%M%S)-$label-XXXXXXXX")
    for file in runs.csv summary.csv; do printf '\357\273\277' > "$session/$file"; done
    runs_header=(label mode id m k n run seconds status exit_code log)
    summary_header=(label mode id m k n run1_seconds run2_seconds run3_seconds run4_seconds run5_seconds average_seconds successful_runs status result)
    if ((profile)); then
        stages=(read_seconds allocation_seconds transpose_seconds multiply_only_seconds write_seconds cleanup_seconds total_seconds)
        runs_header+=("${stages[@]}" parallel_fraction)
        summary_header+=("${stages[@]/#/average_}" parallel_fraction)
        empty_profile=('' '' '' '' '' '' '' '')
    fi
    csv_row "${runs_header[@]}" >> "$session/runs.csv"
    csv_row "${summary_header[@]}" >> "$session/summary.csv"
fi
temporary=''
cleanup() { if [[ -n $temporary ]]; then rm -f -- "$temporary"; fi; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
valid_result() {
    [[ -f $1 ]] || return 1
    awk -v h="$2" -v w="$3" '
        BEGIN { number="^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$" }
        NR==1 { if (NF!=1 || $1 !~ /^[0-9]+$/ || $1+0!=h) bad=1; next }
        NR==2 { if (NF!=1 || $1 !~ /^[0-9]+$/ || $1+0!=w) bad=1; next }
        NR<=h+2 { if (NF!=w) bad=1; for (i=1;i<=NF;i++) if ($i !~ number || sprintf("%g",$i+0) ~ /inf|nan/) bad=1; next }
        NF { bad=1 }
        END { if (NR<h+2 || bad) exit 1 }
    ' "$1"
}
extract_time() {
    awk '
        /^Matrix multiplication completed in[[:space:]]/ {
            text=$0; sub(/^Matrix multiplication completed in[[:space:]]+/,"",text)
            if (text !~ /^[+]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?[[:space:]]*seconds[[:space:]]*$/) { bad=1; next }
            sub(/[[:space:]]*seconds[[:space:]]*$/,"",text)
            value=text+0; count++
            if (value<0 || sprintf("%g",value) ~ /inf|nan/) bad=1
        }
        END { if (bad || count!=1) exit 1; printf "%.17g",value }
    ' "$1"
}
extract_profile() {
    local marker
    case "$1" in
        serial) marker=SERIAL_PROFILE_SECONDS ;;
        myomp) marker=OMP_PROFILE_SECONDS ;;
        mympi) marker=MPI_PROFILE_SECONDS ;;
    esac
    awk -F, -v marker="$marker" '
        BEGIN { number="^[+]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$" }
        { sub(/\r$/, "") }
        $1 == marker {
            count++
            if (NF != 8) { bad=1; next }
            for (i=2; i<=NF; i++) {
                if ($i !~ number || sprintf("%g",$i+0) ~ /inf|nan/) bad=1
                elapsed[i]=$i+0
            }
            if (elapsed[8] <= 0 || elapsed[5] > elapsed[8]) bad=1
        }
        END {
            if (bad || count != 1) exit 1
            for (i=2; i<=8; i++) printf "%.17g,",elapsed[i]
            printf "%.17g",elapsed[5]/elapsed[8]
        }
    ' "$2"
}
average_profile() {
    printf '%s\n' "$@" | awk -F, '
        { for (i=1; i<=7; i++) elapsed[i]+=$i }
        END {
            for (i=1; i<=7; i++) printf "%.17g,",elapsed[i]/NR
            printf "%.17g\n",elapsed[4]/elapsed[7]
        }
    '
}
failed=0
benchmark_mode() {
    local mode=$1
    shift
    local mode_dir="$session/$mode"
    local i id successes result_path run log code status seconds average overall result run_profile
    local -a times profiles row profile_fields
    mkdir -- "$mode_dir" "$mode_dir/logs"
    for i in "${!ids[@]}"; do
        id=${ids[i]}; times=('' '' '' '' ''); profiles=(); successes=0
        result_path="$mode_dir/C_$id.txt"
        for run in 1 2 3 4 5; do
            temporary="$mode_dir/.C_${id}_run$run.tmp.txt"
            log="$mode_dir/logs/case_${id}_run$run.log"
            code=0; status=ok; seconds=''
            "$@" --pathA "${a_files[$id]}" --pathB "${b_files[$id]}" --pathC "$temporary" > "$log" 2>&1 || code=$?
            if ((code != success_code)); then status=exit_code
            elif ! valid_result "$temporary" "${rows[i]}" "${cols[i]}"; then status=invalid_result
            elif ! seconds=$(extract_time "$log"); then status=timing_count_or_invalid
            elif ((profile)) && ! run_profile=$(extract_profile "$mode" "$log"); then status=profile_count_or_invalid
            fi
            if [[ $status == ok ]]; then
                if mv -f -- "$temporary" "$result_path"; then
                    times[run-1]=$seconds; successes=$((successes+1))
                    if ((profile)); then profiles+=("$run_profile"); fi
                else status=result_publish_error; fi
            fi
            if [[ $status != ok ]]; then seconds=''; failed=1; fi
            rm -f -- "$temporary"; temporary=''
            row=("$label" "$mode" "$id" "${rows[i]}" "${inner[i]}" "${cols[i]}" "$run" "$seconds" "$status" "$code" "$log")
            if ((profile)); then
                profile_fields=("${empty_profile[@]}")
                if [[ $status == ok ]]; then IFS=, read -r -a profile_fields <<< "$run_profile"; fi
                row+=("${profile_fields[@]}")
            fi
            csv_row "${row[@]}" >> "$session/runs.csv"
            printf '%s, case %s, run %s/5: %s %s\n' "$mode" "$id" "$run" "$status" "$seconds"
        done
        average=''; overall=failed; result=''
        if ((successes == 5)); then
            average=$(printf '%s\n' "${times[@]}" | awk '{ sum+=$1 } END { printf "%.17g",sum/5 }')
            overall=ok
        fi
        [[ ! -f $result_path ]] || result=$result_path
        row=("$label" "$mode" "$id" "${rows[i]}" "${inner[i]}" "${cols[i]}" "${times[@]}" "$average" "$successes" "$overall" "$result")
        if ((profile)); then
            profile_fields=("${empty_profile[@]}")
            if [[ $overall == ok ]]; then IFS=, read -r -a profile_fields < <(average_profile "${profiles[@]}"); fi
            row+=("${profile_fields[@]}")
        fi
        csv_row "${row[@]}" >> "$session/summary.csv"
    done
}

for mode in "${modes[@]}"; do
    case "$mode" in
        serial) launch=(./serial) ;;
        myomp) launch=(env "OMP_NUM_THREADS=$omp_threads" OMP_DYNAMIC=FALSE ./myomp) ;;
        mympi)
            launch=(mpiexec -n "$mpi_processes")
            if ((mpi_bind_core)) || [[ -n $mpi_threads && $mpi_threads -gt 1 ]]; then
                mpi_path=$(readlink -f -- "$(command -v mpiexec)" || true)
                mpi_version=$(mpiexec --version 2>&1 || true)
                if [[ ${mpi_path##*/} == *.openmpi || ${mpi_path##*/} == orterun ||
                      $mpi_version == *'Open MPI'* || $mpi_version == *'OpenRTE'* ]]; then
                    if ((mpi_bind_core)); then
                        launch+=(--map-by core --bind-to core --report-bindings)
                    else
                        launch+=(--map-by "slot:PE=$mpi_threads" --bind-to core)
                    fi
                elif ((mpi_bind_core)); then
                    [[ $mpi_version == *'HYDRA build details:'* ]] ||
                        die '--mpi-bind-core requires an Open MPI or Hydra launcher'
                    launch+=(-map-by core -bind-to core)
                fi
            fi
            mpi_env=()
            if [[ -n $mpi_threads ]]; then
                mpi_env+=("OMP_NUM_THREADS=$mpi_threads" OMP_DYNAMIC=FALSE)
            fi
            if ((mpi_bind_core)); then
                # OpenMP workers inherit the rank's CPU affinity from the launcher.
                mpi_env+=(OMP_PROC_BIND=FALSE)
            fi
            if [[ -n $mpi_threads ]] || ((mpi_bind_core)); then
                launch=(env "${mpi_env[@]}" "${launch[@]}")
            fi
            launch+=(./mympi) ;;
    esac
    printf '%s command:' "$mode"
    printf ' %q' "${launch[@]}"
    printf '\n'
    if ((!dry_run)); then
        benchmark_mode "$mode" "${launch[@]}"
    fi
done
if ((dry_run)); then
    for i in "${!ids[@]}"; do
        printf 'Case %s: %sx%s * %sx%s; 5 calls per mode\n' "${ids[i]}" "${rows[i]}" "${inner[i]}" "${inner[i]}" "${cols[i]}"
    done
    exit 0
fi
printf 'Summary: %s/summary.csv\n' "$session"
exit "$failed"
