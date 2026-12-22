# ICON uenv, get it with: uenv image pull icon/26.7:v1
export ICON_UENV="icon/26.7:v1"

# Panes of a tmi session enter its uenv. The shell uenv starts reads this file
# again, with UENV_MOUNT_LIST set.
if [ -n "$TMUX" ] && [ -n "$JC_UENV" ] && [ -z "$UENV_MOUNT_LIST" ]; then
    if uenv image inspect "$JC_UENV" >/dev/null; then
        exec uenv start --view default "$JC_UENV"
    fi
    echo "No uenv $JC_UENV, this is a plain shell" >&2
fi

loadUenv() {
    uenv start --view default "${1:-$ICON_UENV}"
}

# tmi SESSION [UENV]: create or attach to a tmux session whose panes all run in
# UENV (default $ICON_UENV)
tmi() {
    local session=$1 image=${2:-$ICON_UENV} current
    if [ -z "$session" ]; then
        echo "Usage: tmi SESSION [UENV]" >&2
        return 1
    fi
    if tmux has-session -t "=$session" 2>/dev/null; then
        current=$(tmux show-environment -t "=$session" JC_UENV 2>/dev/null)
        current=${current#JC_UENV=}
        if [ -z "$current" ]; then
            echo "tmi: $session has no uenv, attach to it with tma" >&2
            return 1
        elif [ -n "$2" ] && [ "$current" != "$2" ]; then
            echo "tmi: $session runs in $current" >&2
            return 1
        fi
    else
        uenv image inspect "$image" >/dev/null || return
        # A tmux server started in a uenv keeps all its sessions in that uenv
        if tmux show-environment -g UENV_MOUNT_LIST &>/dev/null ||
            { [ -n "$UENV_MOUNT_LIST" ] && ! tmux list-sessions &>/dev/null; }; then
            echo "tmi: the tmux server must be started outside a uenv" >&2
            return 1
        fi
        tmux -u new-session -d -s "$session" -e JC_UENV="$image" || return
    fi
    if [ -n "$TMUX" ]; then
        tmux switch-client -t "=$session"
    else
        tmux -u attach -t "=$session"
    fi
}

alias sq='squeue -u jcanton -o "%.8i %.8u %.7a %.9P %.30j %.8T %.13S %.10M %.10L %.6D %.5C %.11r %E"'
export PROJECT="/capstor/store/cscs/userlab/cwd01/jcanton"
alias pr='cd $PROJECT'

# The self-built nvim doesn't find its runtime by itself
export VIMRUNTIME="$HOME/.local/repo/neovim/runtime"

export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && . "$NVM_DIR/bash_completion"

[ -r "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

export UV_CACHE_DIR=/capstor/store/cscs/userlab/cwd01/jcanton/.uv-cache
export UV_LINK_MODE=hardlink

# GT4Py emits UTF-8 identifiers (e.g. z_ifvᐞ0). CMake takes the compiler from CXX,
# else the first c++ on PATH, which here is an old /usr/bin/c++ that rejects them with
# "stray '\341' in program". Point it at the uenv compiler instead.
# NOTE: after changing this, delete .gt4py_cache -- GT4Py caches a prototype
# compile_commands.json and replays the old compiler command verbatim.
useUenvCompilers() {
    local cxx
    cxx=$(command -v g++) || return 0
    case "$cxx" in
    /usr/bin/*) return 0 ;; # system compiler, too old: leave CXX unset
    esac
    export CXX="$cxx"
    export CC="$(command -v gcc)"
}
useUenvCompilers

#export GT4PY_BUILD_CACHE_DIR=/capstor/scratch/cscs/jcanton/gt4py_cache/

function buildIcon4py() {
    export PYTHONOPTIMIZE=2
    export GHEX_USE_GPU=ON
    export GHEX_GPU_TYPE=NVIDIA
    export GHEX_GPU_ARCH="80;90"
    export GHEX_TRANSPORT_BACKEND=MPI
    export MPICH_CXX=$(which g++)
    export MPICH_CC=$(which gcc)
    export MPICH_GPU_SUPPORT_ENABLED=1
    useUenvCompilers
    uv sync --no-binary-package mpi4py --extra all --extra distributed --extra cuda13 --python $(which python) --refresh --group scripts
}
export GT4PY_BUILD_CACHE_LIFETIME=persistent
export GT4PY_UNSTRUCTURED_HORIZONTAL_HAS_UNIT_STRIDE=1

export ICON4PY_ENABLE_TESTDATA_DOWNLOAD=false

# >>> icon4py dev scripts >>>
# The scripts/* shebang uses "uv run --isolated", which rebuilds a throwaway
# environment on every call (~4s). Invoking uv ourselves bypasses it (~0.3s).
# See C2SM/icon4py#1419.
_i4_run() {
    local entry=$1
    shift
    local root venv
    root=$(git rev-parse --show-toplevel 2>/dev/null) || {
        echo "i4: not in a git repo" >&2
        return 1
    }
    [ -f "$root/$entry" ] || {
        echo "i4: no $entry in $root" >&2
        return 1
    }
    venv="$root/.venv/bin/python"
    # Pin to the venv's own interpreter: without this uv follows .python-version and
    # deletes/rebuilds a venv that was created with a different python.
    if [ -x "$venv" ]; then
        (cd "$root" && UV_PYTHON="$venv" uv run -q --frozen --group scripts python3 "$entry" "$@")
    else
        (cd "$root" && uv run -q --frozen --group scripts python3 "$entry" "$@")
    fi
}
i4() { _i4_run scripts/run "$@"; } # e.g. i4 inspect-savepoints savepoints -e exclaim_ape_aesPhys
i4t() { _i4_run scripts/test "$@"; }
# <<< icon4py dev scripts <<<
