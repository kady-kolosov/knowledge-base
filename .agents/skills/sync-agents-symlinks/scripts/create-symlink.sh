#!/bin/sh
# Synchronize local agent links on macOS and Linux.
set -eu
unset CDPATH

usage() {
    cat <<'EOF'
Usage: create-symlink.sh [-Verify | --verify | -h | --help]

Synchronize Claude, Gemini, and GigaCode links with .agents/ and AGENTS.md.
The repository root is derived from this script's location, not from the cwd.

Modes:
  (default)            Apply missing changes and verify the result.
  -Verify, --verify    Check without writing; exit 0 only if synchronized.
  -h, --help           Show this help.

Exit codes:
  0  synchronization succeeded or verification passed
  1  verification found pending changes
  2  conflict found; the initial preflight made no changes
  3  invalid invocation, unsupported OS, or execution error
EOF
}

verify=0
case "$#" in
    0)
        ;;
    1)
        case "$1" in
            -Verify|--verify)
                verify=1
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                printf '[ERROR] unknown argument: %s\n' "$1" >&2
                usage >&2
                exit 3
                ;;
        esac
        ;;
    *)
        printf '[ERROR] too many arguments\n' >&2
        usage >&2
        exit 3
        ;;
esac

case "$(uname -s)" in
    Darwin|Linux)
        ;;
    *)
        printf '[ERROR] macOS or Linux is required; use create-junctions on Windows\n' >&2
        exit 3
        ;;
esac

case "$0" in
    */*)
        script_path=$0
        ;;
    *)
        script_path=$(command -v "$0" 2>/dev/null) || {
            printf '[ERROR] cannot locate the script: %s\n' "$0" >&2
            exit 3
        }
        ;;
esac
script_dir=$(CDPATH= cd -L "$(dirname "$script_path")" 2>/dev/null && pwd -L) || {
    printf '[ERROR] cannot determine the script directory\n' >&2
    exit 3
}
ROOT=$(CDPATH= cd -L "$script_dir/../../../.." 2>/dev/null && pwd -L) || {
    printf '[ERROR] cannot determine the repository root\n' >&2
    exit 3
}
AGENTS_MD=$ROOT/AGENTS.md

if [ ! -d "$ROOT/.agents" ]; then
    printf '[ERROR] .agents directory not found: %s\n' "$ROOT/.agents" >&2
    exit 3
fi
AGENTS_ROOT=$(CDPATH= cd -P "$ROOT/.agents" 2>/dev/null && pwd -P) || {
    printf '[ERROR] cannot canonicalize .agents directory: %s\n' "$ROOT/.agents" >&2
    exit 3
}
if [ ! -f "$AGENTS_MD" ]; then
    printf '[ERROR] AGENTS.md not found: %s\n' "$AGENTS_MD" >&2
    exit 3
fi
if [ ! -r "$AGENTS_ROOT" ] || [ ! -x "$AGENTS_ROOT" ]; then
    printf '[ERROR] .agents directory is not readable/searchable: %s\n' "$AGENTS_ROOT" >&2
    exit 3
fi

is_ignored() {
    case "$1" in
        .DS_Store|._*|.directory|Thumbs.db|ehthumbs.db|desktop.ini)
            return 0
            ;;
    esac
    return 1
}

# Resolve symlinks and dot segments in existing directory components.
# The final component is deliberately not followed: it is an .agents entry.
canonicalize_path() {
    _path=$1
    _current=/
    _rest=$_path
    while [ -n "$_rest" ]; do
        _rest=${_rest#/}
        [ -n "$_rest" ] || break
        case "$_rest" in
            */*)
                _part=${_rest%%/*}
                _rest=${_rest#*/}
                ;;
            *)
                _part=$_rest
                _rest=
                ;;
        esac
        case "$_part" in
            ''|.)
                continue
                ;;
            ..)
                if [ "$_current" != / ]; then
                    _current=${_current%/*}
                    [ -n "$_current" ] || _current=/
                fi
                continue
                ;;
        esac
        if [ "$_current" = / ]; then
            _next=/$_part
        else
            _next=$_current/$_part
        fi
        if [ -d "$_next" ]; then
            _current=$(cd -P "$_next" 2>/dev/null && pwd -P) || return 1
        else
            _current=$_next
        fi
    done
    printf '%s\n' "$_current"
}

resolve_link_target() {
    _link=$1
    _target=$(readlink "$_link") || return 1
    case "$_target" in
        /*)
            _candidate=$_target
            ;;
        *)
            _candidate=${_link%/*}/$_target
            ;;
    esac
    while [ "$_candidate" != / ] && [ "${_candidate%/}" != "$_candidate" ]; do
        _candidate=${_candidate%/}
    done
    while [ "${_candidate%/.}" != "$_candidate" ]; do
        _candidate=${_candidate%/.}
        while [ "$_candidate" != / ] && [ "${_candidate%/}" != "$_candidate" ]; do
            _candidate=${_candidate%/}
        done
    done
    [ "$_candidate" != / ] || return 1
    _base=${_candidate##*/}
    if [ "$_base" = .. ]; then
        _resolved=$(canonicalize_path "$_candidate") || return 1
    else
        _parent=${_candidate%/*}
        [ -n "$_parent" ] || _parent=/
        _resolved=$(canonicalize_path "$_parent") || return 1
        if [ "$_resolved" = / ]; then
            _resolved=/$_base
        else
            _resolved=$_resolved/$_base
        fi
    fi
    printf '%s\n' "$_resolved"
}

is_inside_agents() {
    case "$1" in
        "$AGENTS_ROOT"/*)
            return 0
            ;;
    esac
    return 1
}

has_agents_suffix_for() {
    case "$1" in
        */.agents/"$2")
            return 0
            ;;
    esac
    return 1
}

is_expected_name() {
    _expected_name=$1
    is_ignored "$_expected_name" && return 1
    [ -e "$AGENTS_ROOT/$_expected_name" ] || [ -L "$AGENTS_ROOT/$_expected_name" ]
}

is_git_tool_stub() {
    _stub_path=$1
    _stub_name=$2
    [ -f "$_stub_path" ] && [ ! -L "$_stub_path" ] || return 1
    _stub_expected="../.agents/$_stub_name"
    printf '%s' "$_stub_expected" | cmp -s - "$_stub_path" && return 0
    printf '%s\n' "$_stub_expected" | cmp -s - "$_stub_path" && return 0
    printf '%s\r\n' "$_stub_expected" | cmp -s - "$_stub_path" && return 0
    return 1
}

is_git_instruction_stub() {
    _stub_path=$1
    [ -f "$_stub_path" ] && [ ! -L "$_stub_path" ] || return 1
    printf '%s' 'AGENTS.md' | cmp -s - "$_stub_path" && return 0
    printf '%s\n' 'AGENTS.md' | cmp -s - "$_stub_path" && return 0
    printf '%s\r\n' 'AGENTS.md' | cmp -s - "$_stub_path" && return 0
    return 1
}

CONFLICTS=0
PENDING=0

report_conflict() {
    printf '[CONFLICT] %s\n' "$1" >&2
    CONFLICTS=$((CONFLICTS + 1))
}

classify_expected_link() {
    _tool=$1
    _name=$2
    _dst=$ROOT/$_tool/$_name
    _src=$AGENTS_ROOT/$_name
    PLAN_KIND=create
    PLAN_REASON=

    if [ -L "$_dst" ]; then
        if [ "$(readlink "$_dst")" = "../.agents/$_name" ] &&
            { [ -e "$_dst" ] || [ -L "$_src" ]; }; then
            PLAN_KIND=keep
            return 0
        fi
        _resolved=$(resolve_link_target "$_dst") || _resolved=
        if [ -n "$_resolved" ] &&
            { is_inside_agents "$_resolved" ||
                has_agents_suffix_for "$_resolved" "$_name"; }; then
            PLAN_KIND=replace
            return 0
        fi
        PLAN_KIND=conflict
        PLAN_REASON="$_dst is a link to a non-repository target: $(readlink "$_dst")"
        return 0
    fi

    if [ -e "$_dst" ]; then
        if is_git_tool_stub "$_dst" "$_name"; then
            PLAN_KIND=replace
        else
            PLAN_KIND=conflict
            PLAN_REASON="$_dst is occupied; expected a symlink to $_src"
        fi
    fi
}

classify_wrapper() {
    _name=$1
    _path=$ROOT/$_name
    PLAN_KIND=create
    PLAN_REASON=

    if [ -L "$_path" ]; then
        if [ "$(readlink "$_path")" = "AGENTS.md" ] && [ -f "$_path" ]; then
            PLAN_KIND=keep
        else
            PLAN_KIND=replace
        fi
        return 0
    fi

    if [ -d "$_path" ]; then
        PLAN_KIND=conflict
        PLAN_REASON="$_path exists and is a directory"
    elif [ -e "$_path" ]; then
        if is_git_instruction_stub "$_path"; then
            PLAN_KIND=replace
        else
            PLAN_KIND=conflict
            PLAN_REASON="$_path exists and is not an AGENTS.md symlink"
        fi
    fi
}

preflight() {
    CONFLICTS=0
    for tool in .claude .gemini .gigacode; do
        tdir=$ROOT/$tool
        if [ -L "$tdir" ]; then
            report_conflict "$tdir is a symlink; expected a plain directory"
        elif [ -e "$tdir" ] && [ ! -d "$tdir" ]; then
            report_conflict "$tdir exists and is not a directory"
        fi
        if [ -d "$tdir" ] && [ ! -L "$tdir" ] &&
            { [ ! -r "$tdir" ] || [ ! -x "$tdir" ]; }; then
            printf '[ERROR] directory is not readable/searchable: %s\n' "$tdir" >&2
            exit 3
        fi
    done

    for tool in .claude .gemini .gigacode; do
        tdir=$ROOT/$tool
        if [ -L "$tdir" ] || [ ! -d "$tdir" ]; then
            continue
        fi
        for src in "$AGENTS_ROOT"/* "$AGENTS_ROOT"/.[!.]* "$AGENTS_ROOT"/..?*; do
            [ -e "$src" ] || [ -L "$src" ] || continue
            name=${src##*/}
            is_ignored "$name" && continue
            classify_expected_link "$tool" "$name"
            if [ "$PLAN_KIND" = conflict ]; then
                report_conflict "$PLAN_REASON"
            fi
        done
    done

    for name in CLAUDE.md GEMINI.md GIGACODE.md; do
        classify_wrapper "$name"
        if [ "$PLAN_KIND" = conflict ]; then
            report_conflict "$PLAN_REASON"
        fi
    done

    [ "$CONFLICTS" -eq 0 ]
}

show_pending() {
    PENDING=0

    for tool in .claude .gemini .gigacode; do
        tdir=$ROOT/$tool
        if [ ! -e "$tdir" ] && [ ! -L "$tdir" ]; then
            printf '[PENDING] create directory: %s\n' "$tdir"
            PENDING=$((PENDING + 1))
        fi
    done

    for tool in .claude .gemini .gigacode; do
        tdir=$ROOT/$tool
        for src in "$AGENTS_ROOT"/* "$AGENTS_ROOT"/.[!.]* "$AGENTS_ROOT"/..?*; do
            [ -e "$src" ] || [ -L "$src" ] || continue
            name=${src##*/}
            is_ignored "$name" && continue
            classify_expected_link "$tool" "$name"
            if [ "$PLAN_KIND" = create ]; then
                printf '[PENDING] create symlink: %s -> ../.agents/%s\n' \
                    "$ROOT/$tool/$name" "$name"
                PENDING=$((PENDING + 1))
            elif [ "$PLAN_KIND" = replace ]; then
                printf '[PENDING] replace symlink: %s -> ../.agents/%s\n' \
                    "$ROOT/$tool/$name" "$name"
                PENDING=$((PENDING + 1))
            elif [ "$PLAN_KIND" = conflict ]; then
                report_conflict "$PLAN_REASON"
            fi
        done

        if [ -L "$tdir" ] || [ ! -d "$tdir" ]; then
            continue
        fi
        for dst in "$tdir"/* "$tdir"/.[!.]* "$tdir"/..?*; do
            [ -e "$dst" ] || [ -L "$dst" ] || continue
            name=${dst##*/}
            is_ignored "$name" && continue
            is_expected_name "$name" && continue
            if [ -L "$dst" ]; then
                resolved=$(resolve_link_target "$dst") || resolved=
                if [ -n "$resolved" ] && is_inside_agents "$resolved"; then
                    printf '[PENDING] remove stale symlink: %s -> %s\n' \
                        "$dst" "$(readlink "$dst")"
                    PENDING=$((PENDING + 1))
                fi
            elif [ ! -d "$dst" ] && is_git_tool_stub "$dst" "$name"; then
                printf '[PENDING] remove git stub: %s\n' "$dst"
                PENDING=$((PENDING + 1))
            fi
        done
    done

    for name in CLAUDE.md GEMINI.md GIGACODE.md; do
        classify_wrapper "$name"
        if [ "$PLAN_KIND" = create ]; then
            printf '[PENDING] create symlink: %s -> AGENTS.md\n' "$ROOT/$name"
            PENDING=$((PENDING + 1))
        elif [ "$PLAN_KIND" = replace ]; then
            printf '[PENDING] replace symlink: %s -> AGENTS.md\n' "$ROOT/$name"
            PENDING=$((PENDING + 1))
        elif [ "$PLAN_KIND" = conflict ]; then
            report_conflict "$PLAN_REASON"
        fi
    done

    [ "$CONFLICTS" -eq 0 ]
}

show_ok() {
    _links=0
    _wrappers=0
    for tool in .claude .gemini .gigacode; do
        for src in "$AGENTS_ROOT"/* "$AGENTS_ROOT"/.[!.]* "$AGENTS_ROOT"/..?*; do
            [ -e "$src" ] || [ -L "$src" ] || continue
            name=${src##*/}
            is_ignored "$name" && continue
            classify_expected_link "$tool" "$name"
            if [ "$PLAN_KIND" = keep ]; then
                printf '[OK] %s -> %s [symlink]\n' \
                    "$ROOT/$tool/$name" "$(readlink "$ROOT/$tool/$name")"
                _links=$((_links + 1))
            fi
        done
    done
    for name in CLAUDE.md GEMINI.md GIGACODE.md; do
        classify_wrapper "$name"
        if [ "$PLAN_KIND" = keep ]; then
            printf '[OK] %s -> %s [symlink]\n' "$ROOT/$name" "$(readlink "$ROOT/$name")"
            _wrappers=$((_wrappers + 1))
        fi
    done
    printf '[OK] verified %d links and %d instruction links\n' "$_links" "$_wrappers"
}

apply_sync() {
    for tool in .claude .gemini .gigacode; do
        tdir=$ROOT/$tool
        if [ ! -e "$tdir" ] && [ ! -L "$tdir" ]; then
            mkdir "$tdir"
        fi
    done

    for tool in .claude .gemini .gigacode; do
        for src in "$AGENTS_ROOT"/* "$AGENTS_ROOT"/.[!.]* "$AGENTS_ROOT"/..?*; do
            [ -e "$src" ] || [ -L "$src" ] || continue
            name=${src##*/}
            is_ignored "$name" && continue
            classify_expected_link "$tool" "$name"
            dst=$ROOT/$tool/$name
            case "$PLAN_KIND" in
                keep)
                    ;;
                create)
                    ln -s "../.agents/$name" "$dst"
                    ;;
                replace)
                    rm "$dst"
                    ln -s "../.agents/$name" "$dst"
                    ;;
                *)
                    printf '[ERROR] unexpected conflict after preflight: %s\n' \
                        "$PLAN_REASON" >&2
                    return 1
                    ;;
            esac
        done

        tdir=$ROOT/$tool
        for dst in "$tdir"/* "$tdir"/.[!.]* "$tdir"/..?*; do
            [ -e "$dst" ] || [ -L "$dst" ] || continue
            name=${dst##*/}
            is_ignored "$name" && continue
            is_expected_name "$name" && continue
            if [ -L "$dst" ]; then
                resolved=$(resolve_link_target "$dst") || resolved=
                if [ -n "$resolved" ] && is_inside_agents "$resolved"; then
                    rm "$dst"
                fi
            elif [ ! -d "$dst" ] && is_git_tool_stub "$dst" "$name"; then
                rm "$dst"
            fi
        done
    done

    for name in CLAUDE.md GEMINI.md GIGACODE.md; do
        classify_wrapper "$name"
        path=$ROOT/$name
        case "$PLAN_KIND" in
            keep)
                ;;
            create)
                ln -s AGENTS.md "$path"
                ;;
            replace)
                rm "$path"
                ln -s AGENTS.md "$path"
                ;;
            *)
                printf '[ERROR] unexpected conflict after preflight: %s\n' \
                    "$PLAN_REASON" >&2
                return 1
                ;;
        esac
    done
}

if ! preflight; then
    printf '[ERROR] no files were changed\n' >&2
    exit 2
fi

if [ "$verify" -eq 1 ]; then
    if ! show_pending; then
        printf '[ERROR] no files were changed\n' >&2
        exit 2
    fi
    if [ "$PENDING" -gt 0 ]; then
        printf '[ERROR] synchronization is required; no files were changed\n' >&2
        exit 1
    fi
    show_ok
    exit 0
fi

if ! apply_sync; then
    exit 3
fi

if ! preflight; then
    printf '[ERROR] post-apply verification found conflicts\n' >&2
    exit 3
fi

if ! show_pending; then
    printf '[ERROR] post-apply verification found conflicts\n' >&2
    exit 3
fi
if [ "$PENDING" -gt 0 ]; then
    printf '[ERROR] post-apply verification found pending changes\n' >&2
    exit 3
fi

printf '[OK] synchronized\n'
printf '[OK] run with -Verify to check the result\n'
exit 0
