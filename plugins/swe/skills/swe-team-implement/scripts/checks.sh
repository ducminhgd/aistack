#!/usr/bin/env bash
# Formatting, linting, unit tests and Trivy scans for swe-team-implement.
#
#   checks.sh format-file   PostToolUse hook: format and lint the file that was just edited.
#   checks.sh gate          PreToolUse hook: before `git push`, run tests and scans; ask the user if any did not pass.
#   checks.sh all [BASE]    Lint the files changed since BASE (default HEAD), run tests and scans, print the results.
#
# What runs is detected from the project, never read from a command file, so editing a file in the repository cannot
# add a command to these hooks. Tests and Docker builds still run the project's own code: use on trusted repositories.
# The hooks need jq. Works with bash 3.2.

# On Windows, hooks run this file in Git Bash; the PowerShell version does the work there.
case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*)
        exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "${0%.sh}.ps1")" "$@"
        ;;
esac

export TRIVY_DISABLE_TELEMETRY=true TRIVY_SKIP_VERSION_CHECK=true
WORK_DIR=.team-implement
results=()
not_passed=()
any_failed=no

have() { command -v "$1" >/dev/null 2>&1; }

# record STATUS NAME DETAIL
record() {
    local line
    line=$(printf '%-8s%s: %s' "$1" "$2" "$3")
    results+=("$line")
    if [ "$1" != PASS ]; then
        not_passed+=("$(printf '%-8s%s: %s' "$1" "$2" "$(printf '%s' "$3" | tail -c 300)")")
    fi
    if [ "$1" = FAIL ]; then any_failed=yes; fi
}

local_bin() { [ -x "$ROOT/node_modules/.bin/$1" ] && printf '%s' "$ROOT/node_modules/.bin/$1"; }

# Set FORMAT to the format command for a file, only where the project or the language sets a style.
formatter_for() {
    FORMAT=()
    local file=$1 prettier
    case $file in
        *.py)
            if [ -f "$ROOT/ruff.toml" ] || [ -f "$ROOT/.ruff.toml" ] ||
                grep -qF '[tool.ruff' "$ROOT/pyproject.toml" 2>/dev/null; then
                FORMAT=(ruff format "$file")
            fi
            ;;
        *.go) FORMAT=(gofmt -w "$file") ;;
        *.rs) FORMAT=(rustfmt "$file") ;;
        *.c | *.h | *.cc | *.cpp | *.hpp) [ -f "$ROOT/.clang-format" ] && FORMAT=(clang-format -i "$file") ;;
        *.js | *.jsx | *.ts | *.tsx | *.css)
            prettier=$(local_bin prettier) || return 0
            if ls "$ROOT"/.prettierrc* "$ROOT"/prettier.config.* >/dev/null 2>&1 ||
                grep -qF '"prettier"' "$ROOT/package.json" 2>/dev/null; then
                FORMAT=("$prettier" --write "$file")
            fi
            ;;
    esac
}

# Set LINT to the lint command for a file, or leave it empty.
linter_for() {
    LINT=()
    local file=$1 eslint folder
    case $file in
        *.py) LINT=(ruff check "$file") ;;
        *.go)
            folder=$(dirname "${file#"$ROOT"/}")
            LINT=(go vet "./$folder")
            ;;
        *.js | *.jsx | *.ts | *.tsx)
            eslint=$(local_bin eslint) && LINT=("$eslint" "$file")
            ;;
        *.sh) LINT=(shellcheck "$file") ;;
        *.c | *.h | *.cc | *.cpp | *.hpp)
            [ -f "$ROOT/build/compile_commands.json" ] && LINT=(clang-tidy -p build "$file")
            ;;
    esac
}

is_frozen() {
    local relative=${1#"$ROOT"/} listing entry
    for listing in "$ROOT/$WORK_DIR"/*/frozen.txt; do
        [ -f "$listing" ] || continue
        while read -r entry || [ -n "$entry" ]; do
            entry=${entry%$'\r'}
            entry=${entry%/}
            [ -n "$entry" ] || continue
            case $relative in
                "$entry" | "$entry"/*) return 0 ;;
            esac
        done <"$listing"
    done
    return 1
}

lint_file() {
    local file=$1 name output
    name="lint ${file#"$ROOT"/}"
    linter_for "$file"
    if [ ${#LINT[@]} -eq 0 ]; then
        record SKIPPED "$name" "no linter known for this file"
    elif ! have "${LINT[0]}"; then
        record SKIPPED "$name" "${LINT[0]} is not installed"
    elif output=$(cd "$ROOT" && "${LINT[@]}" 2>&1); then
        record PASS "$name" "$output"
    else
        record FAIL "$name" "${output:-lint failed}"
    fi
}

# Print lint errors for the edited file and return 2, which hands them back to the agent that made the edit.
format_file() {
    local file=$1 folder
    [ -f "$file" ] || return 0
    folder=$(cd "$(dirname "$file")" 2>/dev/null && pwd -P) || return 0
    file=$folder/$(basename "$file")
    case $file in
        "$ROOT/$WORK_DIR"/*) return 0 ;;
        "$ROOT"/*) ;;
        *) return 0 ;;
    esac
    formatter_for "$file"
    if [ ${#FORMAT[@]} -gt 0 ] && have "${FORMAT[0]}" && ! is_frozen "$file"; then
        (cd "$ROOT" && "${FORMAT[@]}") >/dev/null 2>&1
    fi
    lint_file "$file"
    if [ "$any_failed" = yes ]; then
        printf '%s\n' "${results[@]}" >&2
        return 2
    fi
    return 0
}

# run_tests COMMAND...
run_tests() {
    local output code status
    output=$(cd "$ROOT" && "$@" 2>&1)
    code=$?
    status=FAIL
    [ $code -eq 0 ] && status=PASS
    # pytest and unittest exit with 5 when they collect no tests; Python before 3.12 exits with 0.
    if [ $code -eq 5 ] || printf '%s\n' "$output" | grep -q '^Ran 0 tests'; then status=SKIPPED; fi
    record $status "$*" "$(printf '%s' "$output" | tail -c 3000)"
}

unit_tests() {
    local ran=no
    if grep -Eq '^test[[:space:]]*:($|[^=])' "$ROOT/Makefile" 2>/dev/null; then
        run_tests make test
        return
    fi
    if [ -f "$ROOT/go.mod" ]; then
        ran=yes
        run_tests go test ./...
    fi
    if [ -f "$ROOT/Cargo.toml" ]; then
        ran=yes
        run_tests cargo test
    fi
    if have jq && jq -e '(.scripts.test // "") != ""' "$ROOT/package.json" >/dev/null 2>&1; then
        ran=yes
        run_tests npm test
    fi
    if [ -f "$ROOT/pytest.ini" ] || [ -f "$ROOT/pyproject.toml" ] || [ -f "$ROOT/setup.py" ] || [ -d "$ROOT/tests" ]; then
        ran=yes
        if [ -x "$ROOT/.venv/bin/pytest" ]; then
            run_tests "$ROOT/.venv/bin/pytest" -q
        elif [ -f "$ROOT/uv.lock" ]; then
            run_tests uv run pytest -q
        elif have pytest; then
            run_tests pytest -q
        else
            run_tests python3 -m unittest
        fi
    fi
    if [ -f "$ROOT/build/CTestTestfile.cmake" ]; then
        ran=yes
        run_tests ctest --test-dir build --output-on-failure
    fi
    [ $ran = yes ] || record SKIPPED "unit tests" "no test command detected"
}

# trivy_scan NAME REPORT_FILE TRIVY_ARGUMENTS...
trivy_scan() {
    local name=$1 report=$WORK_DIR/scan/$2 output code count
    shift 2
    mkdir -p "$ROOT/$WORK_DIR/scan"
    rm -f "$ROOT/$report" # a stale report must never stand in for this run
    output=$(cd "$ROOT" && trivy "$@" --format json --output "$ROOT/$report" 2>&1)
    code=$?
    count=$(jq '[.Results[]? | (.Vulnerabilities, .Secrets, .Misconfigurations) | .[]?
        | select(.Severity == "CRITICAL" or .Severity == "HIGH")] | length' "$ROOT/$report" 2>/dev/null)
    if [ $code -ne 0 ] || [ -z "$count" ]; then
        record SKIPPED "$name" "not scanned, trivy failed: $(printf '%s' "$output" | tail -c 1000)"
    elif [ "$count" -gt 0 ]; then
        record FAIL "$name" "$count CRITICAL/HIGH, report: $report"
    else
        record PASS "$name" "0 CRITICAL/HIGH, report: $report"
    fi
}

security_scan() {
    local file index=0 name tag output
    if ! have trivy; then
        record SKIPPED trivy "not scanned, trivy is not installed"
        return
    fi
    if ! have jq; then
        record SKIPPED trivy "not scanned, jq is needed to read the report"
        return
    fi
    trivy_scan "trivy source" source.json fs --scanners vuln,secret,misconfig --skip-dirs "$WORK_DIR" .
    while IFS= read -r file; do
        case ${file##*/} in
            *.dockerignore) continue ;;
            Dockerfile* | *.Dockerfile) ;;
            *) continue ;;
        esac
        [ -f "$ROOT/$file" ] || continue
        name="trivy image $file"
        tag=swe-team-implement-scan-$index:local
        if output=$(cd "$ROOT" && docker build -f "$file" -t "$tag" "$(dirname "$file")" 2>&1 </dev/null); then
            trivy_scan "$name" "image-$index.json" image "$tag"
        else
            record SKIPPED "$name" "not scanned, image did not build: $(printf '%s' "$output" | tail -c 1000)"
        fi
        index=$((index + 1))
    done <<<"$(cd "$ROOT" && git ls-files -co --exclude-standard 2>/dev/null)"
}

set_root() {
    local dir=${CLAUDE_PROJECT_DIR:-${1:-.}}
    ROOT=$(cd "$dir" && pwd -P) || exit 2
}

case ${1:-all} in
    format-file)
        if ! have jq; then exit 0; fi
        event=$(cat)
        set_root "$(printf '%s' "$event" | jq -r '.cwd // empty')"
        format_file "$(printf '%s' "$event" | jq -r '.tool_input.file_path // empty')"
        exit $?
        ;;
    gate)
        event=$(cat)
        if ! have jq; then
            case $event in
                *git*push*) printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"swe-team-implement: jq is not installed, so nothing was checked before this push"}}' ;;
            esac
            exit 0
        fi
        printf '%s' "$event" | jq -r '.tool_input.command // empty' |
            grep -Eq '(^|[^[:alnum:]_-])git([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)*[[:space:]]+push($|[^[:alnum:]_-])' ||
            exit 0
        set_root "$(printf '%s' "$event" | jq -r '.cwd // empty')"
        unit_tests
        security_scan
        if [ ${#not_passed[@]} -gt 0 ]; then
            jq -n --arg reason "swe-team-implement, before push:
$(printf '%s\n' "${not_passed[@]}")" \
                '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $reason}}'
        fi
        ;;
    all)
        set_root
        base=${2:-HEAD}
        changed=$(cd "$ROOT" && git diff --name-only "$base" && git ls-files -o --exclude-standard) || {
            echo "cannot list changed files" >&2
            exit 1
        }
        while IFS= read -r file; do
            [ -n "$file" ] && [ -f "$ROOT/$file" ] || continue
            linter_for "$ROOT/$file"
            [ ${#LINT[@]} -gt 0 ] && lint_file "$ROOT/$file"
        done <<<"$(printf '%s\n' "$changed" | awk '!seen[$0]++')"
        unit_tests
        security_scan
        printf '%s\n' "${results[@]}"
        [ $any_failed = no ] || exit 1
        ;;
    *)
        echo "usage: checks.sh format-file | gate | all [BASE]" >&2
        exit 2
        ;;
esac
exit 0
