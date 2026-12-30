#!/usr/bin/env bash
#
# Link the dotfiles into $HOME. Safe to re-run, and git hooks re-run it after
# every pull, so files added to the repo get linked on every machine.
#
#   ./bootstrap.sh [--profile NAME] [--dry-run] [--links-only]
#
#   --profile NAME  link conditionals/NAME.links on this machine, and remember it
#   --dry-run       print what would change, change nothing
#   --links-only    skip agent-config and the tmux plugins (what the hooks run)
#
# dots/ mirrors $HOME: every tracked file gets a symlink and the directories
# above it are real directories, so programs writing next to their config
# don't write into this repo. WHOLE_DIRS are linked whole instead. Links to
# files deleted from dots/ are removed.
#
# conditionals/<profile>.links lists per-machine links, one per line: a path
# in conditionals/, then the link's path in $HOME. The profile is the one
# remembered for this clone, else the one named after the machine: mac on
# macOS, else $CLUSTER_NAME or `hostname -s`.
#
# Whatever is in a link's way is moved to originals/<time>/, under the path it
# had in $HOME.
#
# agent-config (Claude Code skills and settings) is cloned next to this repo
# and linked by its own install.sh, which its git hooks re-run after pulls.

if [[ ${BASH_SOURCE[0]} != "$0" ]]; then
    echo "bootstrap.sh: run it as ./bootstrap.sh, don't source it" >&2
    return 1
fi
set -euo pipefail
shopt -s nullglob

# Their programs keep gitignored state inside: lazy-lock.json, vim-plug's plugins.
WHOLE_DIRS=".config/nvim .vim"

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
DOTS=$REPO/dots
CONDITIONALS=$REPO/conditionals
BACKUP=$REPO/originals/$(date +%Y%m%d-%H%M%S)
AGENT_CONFIG=$(dirname "$REPO")/agent-config
AGENT_CONFIG_URL=https://github.com/jcanton/agent-config.git
HOOK_MARKER='Installed by bootstrap.sh'

dry_run=false
# Directories a dry run pretends to have made, one per line.
pretend_dirs=$'\n'

die() {
    echo "bootstrap.sh: $*" >&2
    exit 1
}

run() {
    if ! $dry_run; then "$@"; fi
}

tilde() {
    # shellcheck disable=SC2088 # the ~ is only printed
    echo "~/${1#"$HOME"/}"
}

pretended() { # is $1, or a directory above it, made only by the dry run?
    local dir=$1
    while [[ $dir == "$HOME"/* ]]; do
        if [[ $pretend_dirs == *$'\n'"$dir"$'\n'* ]]; then return 0; fi
        dir=$(dirname "$dir")
    done
    return 1
}

make_dir() {
    run mkdir "$1"
    if $dry_run; then pretend_dirs+=$1$'\n'; fi
    echo "mkdir   $(tilde "$1")"
}

backup() { # move $1 to $BACKUP, under its path relative to $HOME
    local path=$1 dest=$BACKUP/${1#"$HOME"/}
    [[ $path == "$HOME"/* ]] || die "refusing to move $path, it is outside \$HOME"
    [[ ! -e $dest && ! -L $dest ]] || die "$dest already exists"
    run mkdir -p "$(dirname "$dest")"
    run mv "$path" "$dest"
    echo "backup  $(tilde "$path") -> ${dest#"$REPO"/}"
}

unfold() { # replace $1, a link to the repo directory $2, with a real directory
    local dir=$1 src=$2
    if [[ -n $(git -C "$REPO" ls-files --others -- "$src") ]]; then
        die "$(tilde "$dir") links to $src, which holds untracked files; move them out of the repo, then re-run"
    fi
    run rm "$dir"
    echo "unfold  $(tilde "$dir")"
    make_dir "$dir"
}

ensure_dir() { # make $1, in $HOME, a directory outside the repo
    local dir=$1 target
    if [[ $dir == "$HOME" ]] || pretended "$dir"; then return 0; fi
    ensure_dir "$(dirname "$dir")"
    if [[ -L $dir ]]; then
        target=$(readlink "$dir")
        if [[ ${target%/} == "$REPO"/* ]]; then unfold "$dir" "${target%/}"; fi
    elif [[ -e $dir && ! -d $dir ]]; then
        backup "$dir"
        make_dir "$dir"
    elif [[ ! -e $dir ]]; then
        make_dir "$dir"
    fi
}

place() { # symlink $2 to $1
    local src=$1 link=$2 current
    ensure_dir "$(dirname "$link")"
    if ! pretended "$link" && [[ -e $link || -L $link ]]; then
        current=$(readlink "$link" || true)
        if [[ ${current%/} == "$src" ]]; then return 0; fi
        backup "$link"
    fi
    run ln -s "$src" "$link"
    echo "link    $(tilde "$link")"
}

whole_dir() { # the entry of WHOLE_DIRS holding $1, if any
    local dir
    for dir in $WHOLE_DIRS; do
        if [[ $1 == "$dir"/* ]]; then
            echo "$dir"
            return
        fi
    done
}

link_dots() {
    local rel whole linked_whole=
    while IFS= read -r -d '' rel; do
        rel=${rel#dots/}
        if [[ ! -e $DOTS/$rel ]]; then continue; fi # deleted, not yet committed
        whole=$(whole_dir "$rel")
        if [[ -z $whole ]]; then
            place "$DOTS/$rel" "$HOME/$rel"
        elif [[ $whole != "$linked_whole" ]]; then
            place "$DOTS/$whole" "$HOME/$whole"
            linked_whole=$whole
        fi
    done < <(git -C "$REPO" ls-files -z dots)
}

prune_dots() { # remove links to files since deleted from dots/
    local rel link
    while IFS= read -r rel; do
        rel=${rel#dots/}
        link=$HOME/$rel
        if [[ -L $link && ! -e $link && $(readlink "$link") == "$DOTS/$rel" ]]; then
            run rm "$link"
            echo "unlink  $(tilde "$link")"
        fi
    done < <(git -C "$REPO" log --no-renames --diff-filter=D --name-only --format= -- dots | sort -u)
}

link_profile() {
    local profile=$1 src link
    while read -r src link || [[ -n $src ]]; do
        case $src in '' | '#'*) continue ;; esac
        [[ -e $CONDITIONALS/$src ]] || die "$profile.links: no conditionals/$src"
        place "$CONDITIONALS/$src" "$HOME/$link"
    done <"$CONDITIONALS/$profile.links"
}

profiles() {
    local file
    for file in "$CONDITIONALS"/*.links; do
        file=${file##*/}
        printf '%s ' "${file%.links}"
    done
}

detect_profile() {
    local name
    if [[ $(uname -s) == Darwin ]]; then
        echo mac
        return
    fi
    for name in "${CLUSTER_NAME:-}" "$(hostname -s)"; do
        if [[ -n $name && -f $CONDITIONALS/$name.links ]]; then
            echo "$name"
            return
        fi
    done
}

write_hook() { # write the git hook $2 of repo $1 with the content $3
    local repo=$1 hook=$2 content=$3 hooks
    hooks=$(git -C "$repo" rev-parse --git-path hooks)
    if [[ $hooks != /* ]]; then hooks=$repo/$hooks; fi
    if [[ -e $hooks/$hook && $(<"$hooks/$hook") == "$content" ]]; then return 0; fi
    if [[ -e $hooks/$hook ]] && ! grep -q "$HOOK_MARKER" "$hooks/$hook"; then
        echo "bootstrap.sh: $hooks/$hook exists, not replacing it" >&2
        return 0
    fi
    if ! $dry_run; then
        mkdir -p "$hooks"
        echo "$content" >"$hooks/$hook"
        chmod +x "$hooks/$hook"
    fi
    echo "hook    ${repo##*/} $hook"
}

install_hooks() { # make pulls in repo $1 run its script $2 with the option $3, and commits run pre-commit
    local repo=$1 script=$2 option=$3 hook content
    content=$(printf '#!/bin/sh\n# %s in dotfiles: link what the pull added.\nexec "%s/%s" %s\n' "$HOOK_MARKER" "$repo" "$script" "$option")
    # A pull that fast-forwards runs post-merge, one that rebases post-rewrite.
    for hook in post-merge post-rewrite; do
        write_hook "$repo" "$hook" "$content"
    done
    # Not `pre-commit install`: its hook points into uvx's cache, which can be pruned
    content=$(printf '#!/bin/sh\n# %s in dotfiles: format the staged Markdown.\ncommand -v uvx >/dev/null || { echo "uvx not found, skipping pre-commit" >&2; exit 0; }\nexec uvx pre-commit run\n' "$HOOK_MARKER")
    write_hook "$repo" pre-commit "$content"
}

setup_agent_config() {
    if [[ ! -d $AGENT_CONFIG ]]; then
        echo "clone   $AGENT_CONFIG"
        if $dry_run; then return 0; fi
        git clone "$AGENT_CONFIG_URL" "$AGENT_CONFIG"
    fi
    # Claude Code edits settings.json in place; let pulls stash those edits.
    if [[ $(git -C "$AGENT_CONFIG" config --get rebase.autoStash) != true ]]; then
        run git -C "$AGENT_CONFIG" config --local rebase.autoStash true
        echo "config  agent-config rebase.autoStash"
    fi
    install_hooks "$AGENT_CONFIG" install.sh --force
    if $dry_run; then
        "$AGENT_CONFIG/install.sh" --dry-run
    else
        "$AGENT_CONFIG/install.sh"
    fi
}

setup_tmux() { # install TPM and the plugins .tmux.conf lists
    local tpm=$HOME/.tmux/plugins/tpm
    if ! command -v tmux >/dev/null; then
        echo "bootstrap.sh: tmux not found, skipping its plugins" >&2
        return 0
    fi
    if $dry_run; then return 0; fi
    if [[ ! -e $tpm ]]; then git clone https://github.com/tmux-plugins/tpm "$tpm"; fi
    # install_plugins needs a running server: keep one up with a throwaway session
    tmux new-session -d -s __noop 2>/dev/null || true
    tmux set-environment -g TMUX_PLUGIN_MANAGER_PATH "$HOME/.tmux/plugins"
    "$tpm/bin/install_plugins" || echo "bootstrap.sh: installing the tmux plugins failed" >&2
    tmux kill-session -t __noop 2>/dev/null || true
}

profile='' remember=false links_only=false
while (($#)); do
    case $1 in
    --profile) profile=${2:?--profile needs a name}; remember=true; shift 2 ;;
    --dry-run) dry_run=true; shift ;;
    --links-only) links_only=true; shift ;;
    *) die "unknown argument $1, see the top of bootstrap.sh" ;;
    esac
done

if $dry_run; then echo "Dry run, nothing is changed:"; fi
if [[ -z $profile ]]; then
    profile=$(git -C "$REPO" config --get bootstrap.profile || detect_profile)
fi
if [[ -n $profile && ! -f $CONDITIONALS/$profile.links ]]; then
    die "no profile $profile, have: $(profiles)"
fi
if $remember; then run git -C "$REPO" config --local bootstrap.profile "$profile"; fi

link_dots
prune_dots
if [[ -n $profile ]]; then
    link_profile "$profile"
else
    echo "No profile for $(hostname -s), so nothing from conditionals/ is linked. Pick one with --profile: $(profiles)"
fi
install_hooks "$REPO" bootstrap.sh --links-only
if ! $links_only; then
    setup_agent_config
    setup_tmux
fi
