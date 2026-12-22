#!/usr/bin/env bash
# PreToolUse hook: ask the user before a tool call that reaches outside the project.
#
# It only ever answers "ask". For anything inside the project it prints nothing, so the normal permission rules apply.
# Shell commands are checked by reading their text, which catches paths written in the command but not paths built at
# run time or used by the programs the command starts.
# Needs jq. Works with bash 3.2.

# On Windows, hooks run this file in Git Bash; the PowerShell version does the work there.
case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*)
        exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "${0%.sh}.ps1")" "$@"
        ;;
esac

ask() {
    jq -n --arg reason "swe-team-implement: $1" \
        '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $reason}}'
    exit 0
}

if ! command -v jq >/dev/null 2>&1; then
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"swe-team-implement: the path guard needs jq, which is not installed"}}'
    exit 0
fi

# Print the physical path of $1, taken relative to $2, following symlinks. The target need not exist.
resolve() {
    local path=$1 base=$2 depth=${3:-0} out="" part next
    case $path in
        '$HOME'*) path=$HOME${path#'$HOME'} ;;
        '${HOME}'*) path=$HOME${path#'${HOME}'} ;;
        '~') path=$HOME ;;
        '~/'*) path=$HOME/${path#'~/'} ;;
        '~'*) path=/another-users-home/${path#'~'} ;;
    esac
    case $path in
        /*) ;;
        *) path=$base/$path ;;
    esac
    local IFS=/
    set -f
    for part in $path; do
        case $part in
            '' | .) ;;
            ..) out=${out%/*} ;;
            *)
                next=$out/$part
                if [ -L "$next" ] && [ "$depth" -lt 40 ]; then
                    out=$(resolve "$(readlink "$next")" "${out:-/}" $((depth + 1)))
                    [ "$out" = / ] && out=""
                else
                    out=$next
                fi
                ;;
        esac
    done
    printf '%s\n' "${out:-/}"
}

is_within() {
    [ "$2" = / ] && return 0
    case $1 in
        "$2" | "$2"/*) return 0 ;;
    esac
    return 1
}

event=$(cat)
if ! printf '%s' "$event" | jq -e 'type == "object"' >/dev/null 2>&1; then
    ask "the path guard could not read this call"
fi
field() { printf '%s' "$event" | jq -r "$1 // empty"; }

tool=$(field .tool_name)
cwd=$(field .cwd)
project=${CLAUDE_PROJECT_DIR:-$cwd}
[ -n "$project" ] || ask "the path guard does not know the project directory"
cwd=${cwd:-$project}
root=$(resolve "$project" /)

if [ "$root" = / ] || [ "$root" = "$(resolve "$HOME" /)" ]; then
    ask "the project directory is $root, so nothing separates the project from your files"
fi

allowed=("$root")
for dir in /tmp /private/tmp /var/folders /private/var/folders "${TMPDIR:-/tmp}"; do
    allowed+=("$(resolve "$dir" /)")
done
if [ "$tool" = Read ] && [ -n "$CLAUDE_PLUGIN_ROOT" ]; then
    allowed+=("$(resolve "$CLAUDE_PLUGIN_ROOT" /)")
fi

# The one script outside the project that the skill itself has to run.
checks=$(resolve "$(dirname "$0")/checks.sh" "$PWD")

paths=()
if [ "$tool" = Bash ] || [ "$tool" = PowerShell ]; then
    command=$(field .tool_input.command)
    if printf '%s\n' "$command" | grep -Eq '(^|[[:space:];&|(`])(sudo|su|doas)([[:space:]]|$)'; then
        ask "the command raises privileges"
    fi
    if printf '%s\n' "$command" | grep -Eq '(^|[;&|(])[[:space:]]*cd[[:space:]]*($|[;&|)])'; then
        ask "the command changes to your home directory"
    fi
    # Drop URLs, then split into words on everything that can separate a path from its surroundings.
    words=$(printf '%s\n' "$command" |
        sed -E 's#[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]"'\'']*##g' |
        tr ' \t="'\''<>|;&()`:' '\n' |
        sed -E 's#^-[A-Za-z]([/~])#\1#')
    while IFS= read -r word; do
        case $word in
            /* | '~'* | '$HOME'* | '${HOME}'* | .. | ../* | */.. | */../*)
                [ "$(resolve "$word" "$cwd")" = "$checks" ] || paths+=("$word")
                ;;
        esac
    done <<<"$words"
else
    for key in file_path notebook_path path; do
        value=$(field ".tool_input.$key")
        [ -n "$value" ] && paths+=("$value")
    done
    if [ "$tool" = Glob ]; then
        pattern=$(field .tool_input.pattern)
        case $pattern in
            /* | '~'* | ..*) paths+=("$pattern") ;;
        esac
    fi
fi

for path in ${paths[@]+"${paths[@]}"}; do
    case $path in
        /dev/null | /dev/stdin | /dev/stdout | /dev/stderr) continue ;;
    esac
    target=$(resolve "$path" "$cwd")
    inside=no
    for parent in "${allowed[@]}"; do
        if is_within "$target" "$parent"; then
            inside=yes
            break
        fi
    done
    [ "$inside" = yes ] || ask "$tool reaches outside the project: $path"
done
exit 0
