#!/bin/bash
#
# Applies the athena patches to the LineageOS source tree, or removes them.
#
#   device/blackberry/athena/patches/apply.sh [--check|--revert] [--exclude PATTERN]...
#
# Each patch lives at patches/<project path>/<name>.patch and is applied inside
# <project path>. Running it twice is safe: applied patches are skipped.

set -u

PATCHES="$(cd "$(dirname "$0")" && pwd)"
TOP="$(cd "$PATCHES/../../../.." && pwd)"

usage() {
    cat <<'EOF'
usage: apply.sh [--check|--revert] [--exclude PATTERN]...

  --check             report each patch as APPLIED, CLEAN, CONFLICT or EXCLUDED
  --revert            remove every patch again
  --exclude PATTERN   skip patches whose path or file name matches the glob;
                      repeatable. In apply mode an excluded patch that is
                      already applied is reverted, so the tree ends up with
                      every patch except the excluded ones. In revert mode
                      excluded patches are left untouched.
EOF
}

mode=apply
excludes=()

while [ $# -gt 0 ]; do
    case "$1" in
        --check|--revert)
            mode="$1"
            shift
            ;;
        --exclude)
            if [ $# -lt 2 ]; then
                echo "error: --exclude needs a pattern" >&2
                usage >&2
                exit 2
            fi
            excludes+=("$2")
            shift 2
            ;;
        --exclude=*)
            excludes+=("${1#*=}")
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

is_excluded() {
    local rel="$1"
    local base="${1##*/}"
    local pattern
    [ "${#excludes[@]}" -eq 0 ] && return 1
    for pattern in "${excludes[@]}"; do
        # shellcheck disable=SC2053
        if [[ "$rel" == $pattern || "$base" == $pattern ]]; then
            return 0
        fi
    done
    return 1
}

failed=0
while IFS= read -r patch; do
    rel="${patch#"$PATCHES"/}"
    project="$(dirname "$rel")"
    dir="$TOP/$project"

    if is_excluded "$rel"; then
        if [ "$mode" = apply ] && [ -d "$dir" ]; then
            if git -C "$dir" apply --check -R "$patch" 2>/dev/null; then
                if git -C "$dir" apply -R "$patch"; then
                    echo "reverted $rel (excluded)"
                else
                    echo "FAILED   $rel"
                    failed=1
                fi
            elif git -C "$dir" apply --check "$patch" 2>/dev/null; then
                echo "excluded $rel"
            else
                echo "CONFLICT $rel (excluded): $project has changed"
                failed=1
            fi
        elif [ "$mode" = --check ]; then
            echo "EXCLUDED $rel"
        else
            echo "excluded $rel"
        fi
        continue
    fi

    if [ ! -d "$dir" ]; then
        echo "MISSING  $project (not in this checkout)"
        failed=1
        continue
    fi

    if git -C "$dir" apply --check -R "$patch" 2>/dev/null; then
        state=applied
    elif git -C "$dir" apply --check "$patch" 2>/dev/null; then
        state=clean
    else
        state=conflict
    fi

    case "$mode:$state" in
        --check:*)
            echo "${state^^}  $rel" ;;
        apply:applied|--revert:clean)
            echo "skip     $rel" ;;
        apply:clean)
            git -C "$dir" apply "$patch" && echo "applied  $rel" || { echo "FAILED   $rel"; failed=1; } ;;
        --revert:applied)
            git -C "$dir" apply -R "$patch" && echo "reverted $rel" || { echo "FAILED   $rel"; failed=1; } ;;
        *:conflict)
            echo "CONFLICT $rel: $project has changed, update this patch"
            failed=1 ;;
    esac
done < <(find "$PATCHES" -name '*.patch' | sort)

exit $failed
