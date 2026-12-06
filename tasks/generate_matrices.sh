#!/usr/bin/env bash
# Bash 4+, GNU/Linux. Run with bash, not sh. Keep LF line endings.
set -euo pipefail
export LC_ALL=C
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
generator=./generate
matrices_dir=matrices
seed=$(date +%s)
levels=all
minimum=-1
maximum=1
success_code=0
dry_run=0
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
relative() { [[ -n $1 && $1 != /* && $1 != *:* ]] || die "Use a project-relative path: $1"; }
csv_row() {
    local field separator=''
    for field in "$@"; do field=${field//\"/\"\"}; printf '%s"%s"' "$separator" "$field"; separator=,; done
    printf '\r\n'
}
while (($#)); do
    case "$1" in
        --generator|--matrices-dir|--seed|--levels|--min|--max|--success-exit-code)
            (($# >= 2)) || die "Missing value for $1"
            case "$1" in
                --generator) generator=$2 ;; --matrices-dir) matrices_dir=$2 ;; --seed) seed=$2 ;;
                --levels) levels=$2 ;; --min) minimum=$2 ;; --max) maximum=$2 ;; --success-exit-code) success_code=$2 ;;
            esac
            shift 2 ;;
        --dry-run) dry_run=1; shift ;;
        -h|--help)
            cat <<'HELP'
Usage: bash tasks/generate_matrices.sh [options]
  --generator PATH       Project-relative executable (default: ./generate)
  --matrices-dir DIR     Project-relative output directory (default: matrices)
  --seed N               Dimension seed, 1..2147483646 (default: current time)
  --levels LEVEL         all | hundreds | thousands | ten-thousands
  --min N --max N        Integer element bounds (default: -1, 1)
  --success-exit-code N  Expected C++ exit code (default: 0)
  --dry-run              Preview dimensions/commands without creating files
Each level has a random square, a tall result and a wide result.
Existing files are never overwritten. cases.csv records actual dimensions.
HELP
            exit 0 ;;
        *) die "Unknown option: $1" ;;
    esac
done
relative "$generator"; relative "$matrices_dir"
generator=./${generator#./}
[[ $seed =~ ^[1-9][0-9]{0,9}$ ]] && ((seed <= 2147483646)) || die "Seed must be 1..2147483646"
for value in "$minimum" "$maximum"; do
    [[ $value =~ ^-?(0|[1-9][0-9]{0,9})$ ]] || die 'Element bounds must be 32-bit integers'
    ((value >= -2147483648 && value <= 2147483647)) || die 'Element bounds must be 32-bit integers'
done
((minimum < maximum)) || die '--min must be smaller than --max'
[[ $success_code =~ ^(0|[1-9][0-9]{0,2})$ ]] && ((success_code <= 255)) || die 'Exit code must be 0..255'
case "$levels" in all|hundreds|thousands|ten-thousands) ;; *) die "Invalid level: $levels" ;; esac
# Adjust ranges here, keeping at least three positive integers per range.
LOWER=(100 1000 10000)
UPPER=(999 9999 19999)
NAMES=(hundreds thousands ten-thousands)
IDS=(100 1000 10000)
state=$seed
pick() { state=$((state * 48271 % 2147483647)); picked=$(($1 + state % ($2 - $1 + 1))); }
ids=() rows=() inner=() cols=() shapes=()
bytes=0
for level in 0 1 2; do
    [[ $levels == all || $levels == "${NAMES[level]}" ]] || continue
    low=${LOWER[level]}; high=${UPPER[level]}
    ((low > 0 && high >= low+2)) || die 'Invalid dimension range'
    for sample in 0 1 2; do
        pick "$low" "$high"; m=$picked
        if ((sample == 0)); then k=$m; n=$m; shape=square
        else
            n=$m
            while ((n == m)); do pick "$low" "$high"; n=$picked; done
            if (((sample == 1 && m < n) || (sample == 2 && m > n))); then swap=$m; m=$n; n=$swap; fi
            k=$m
            while ((k == m || k == n)); do pick "$low" "$high"; k=$picked; done
            if ((sample == 1)); then shape=tall; else shape=wide; fi
        fi
        ids+=("$((IDS[level]+sample))"); rows+=("$m"); inner+=("$k"); cols+=("$n"); shapes+=("$shape")
        bytes=$((bytes + 16 + 4*(m*k+k*n)))
    done
done
printf 'Generator: %s; seed: %s; binary bytes: %s\n' "$generator" "$seed" "$bytes"
for i in "${!ids[@]}"; do printf 'CASE,%s,%s,%s,%s,%s\n' "${ids[i]}" "${shapes[i]}" "${rows[i]}" "${inner[i]}" "${cols[i]}"; done
make_command() {
    cmd=("$generator" --pathA "$1" --pathB "$2" --heightA "${rows[i]}" --widthA "${inner[i]}"
        --heightB "${inner[i]}" --widthB "${cols[i]}" --min "$minimum" --max "$maximum")
}
if ((dry_run)); then
    for i in "${!ids[@]}"; do
        make_command "$matrices_dir/A_${ids[i]}.bin" "$matrices_dir/B_${ids[i]}.bin"
        printf '%q ' "${cmd[@]}"; printf '\n'
    done
    exit 0
fi
[[ -f $generator && -x $generator ]] || die "Compile Generate first; missing executable: $generator"
for utility in od wc mktemp mv mkdir rm rmdir; do command -v "$utility" >/dev/null || die "Missing utility: $utility"; done
for name in cases.csv; do [[ ! -e $matrices_dir/$name ]] || die "Refusing to overwrite $matrices_dir/$name"; done
for id in "${ids[@]}"; do
    [[ ! -e $matrices_dir/A_$id.bin && ! -e $matrices_dir/B_$id.bin ]] || die "Case $id exists; choose another --matrices-dir"
done
mkdir -p -- "$matrices_dir"
temporary=$(mktemp -d "$matrices_dir/.generate.XXXXXXXX")
cleanup() { rm -f -- "$temporary/A.bin" "$temporary/B.bin" "$temporary/cases.csv"; rmdir -- "$temporary"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
printf '\357\273\277' > "$temporary/cases.csv"
csv_row id shape m k n A B seed min max >> "$temporary/cases.csv"
verify() {
    local file=$1 height=$2 width=$3 size h w
    [[ -f $file ]] || die "Missing matrix: $file"
    size=$(wc -c < "$file")
    ((size == 8+4*height*width)) || die "Invalid matrix length: $file"
    read -r h w < <(od -An -N8 -tu4 "$file")
    [[ $h == "$height" && $w == "$width" ]] || die "Invalid matrix header: $file"
}
for i in "${!ids[@]}"; do
    id=${ids[i]}
    printf 'Generating %s: A=%sx%s, B=%sx%s\n' "$id" "${rows[i]}" "${inner[i]}" "${inner[i]}" "${cols[i]}"
    make_command "$temporary/A.bin" "$temporary/B.bin"
    code=0
    "${cmd[@]}" || code=$?
    ((code == success_code)) || die "Generate failed: case $id, exit $code; expected $success_code"
    verify "$temporary/A.bin" "${rows[i]}" "${inner[i]}"
    verify "$temporary/B.bin" "${inner[i]}" "${cols[i]}"
    mv -- "$temporary/A.bin" "$matrices_dir/A_$id.bin"
    mv -- "$temporary/B.bin" "$matrices_dir/B_$id.bin"
    csv_row "$id" "${shapes[i]}" "${rows[i]}" "${inner[i]}" "${cols[i]}" "A_$id.bin" "B_$id.bin" "$seed" "$minimum" "$maximum" >> "$temporary/cases.csv"
done
mv -- "$temporary/cases.csv" "$matrices_dir/cases.csv"
printf 'Done: %s/cases.csv\n' "$matrices_dir"
