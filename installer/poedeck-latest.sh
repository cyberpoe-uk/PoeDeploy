#!/usr/bin/env bash
set -euo pipefail

poedeck_install_latest() (
    set -euo pipefail
    local repository=https://github.com/cyberpoe-uk/PoeDeck.git
    local checkout tags selected expected ref actual
    local dry_run=false
    if [[ "${1:-}" == --dry-run ]]; then
        dry_run=true
        shift
    fi
    command -v git >/dev/null || { echo 'Install Git before running PoeDeck.' >&2; return 1; }
    tags=$(git ls-remote --tags --refs "$repository") || return 1
    selected=$(awk '$2 ~ /^refs\/tags\/v[0-9]+\.[0-9]+\.[0-9]+$/ { print }' <<< "$tags" | LC_ALL=C sort -k2,2V | tail -n1)
    [[ -n "$selected" ]] || { echo 'No stable PoeDeck release tag was found.' >&2; return 1; }
    read -r expected ref <<< "$selected"
    checkout=$(mktemp -d) || return 1
    trap 'rm -rf -- "$checkout"' EXIT
    git -C "$checkout" init -q || return 1
    git -C "$checkout" fetch -q --depth=1 "$repository" "$ref:$ref" || return 1
    actual=$(git -C "$checkout" rev-parse "$ref") || return 1
    [[ "$actual" == "$expected" ]] || { echo 'The selected tag changed during download.' >&2; return 1; }
    git -C "$checkout" checkout --quiet --detach "$ref" || return 1
    [[ -r "$checkout/install.sh" ]] || { echo 'The selected release has no install.sh.' >&2; return 1; }
    bash -n "$checkout/install.sh" || return 1
    if [[ "$dry_run" == true ]]; then
        printf 'Verified PoeDeck %s: tag %s, commit %s. Dry run; installer not executed.\n' \
            "${ref#refs/tags/}" "$actual" "$(git -C "$checkout" rev-parse HEAD)"
        return 0
    fi
    printf 'Installing PoeDeck %s\n' "${ref#refs/tags/}"
    if [[ ! -t 0 ]] && { true </dev/tty; } 2>/dev/null; then
        bash "$checkout/install.sh" "$@" </dev/tty
    else
        bash "$checkout/install.sh" "$@"
    fi
)

poedeck_install_latest "$@"
