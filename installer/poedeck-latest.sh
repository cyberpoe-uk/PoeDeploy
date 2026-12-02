#!/usr/bin/env bash

poedeck_checkout_cleanup() {
    if [[ -n "${POEDECK_CHECKOUT_DIR:-}" ]]; then
        rm -rf -- "$POEDECK_CHECKOUT_DIR"
        POEDECK_CHECKOUT_DIR=''
    fi
}

# Fetch main once so dependency planning and installation use the same commit.
poedeck_prepare_checkout() {
    local repository=${POEDECK_REPOSITORY:-https://github.com/cyberpoe-uk/PoeDeck.git}
    if [[ -n "${POEDECK_CHECKOUT_DIR:-}" ]]; then
        [[ -d "$POEDECK_CHECKOUT_DIR/.git" ]] || return 1
        [[ "$(git -C "$POEDECK_CHECKOUT_DIR" rev-parse HEAD)" == "$POEDECK_CHECKOUT_COMMIT" ]] || return 1
        git -C "$POEDECK_CHECKOUT_DIR" diff --quiet HEAD --
        return $?
    fi

    command -v git >/dev/null || { echo 'Install Git before running PoeDeck.' >&2; return 1; }
    POEDECK_CHECKOUT_DIR=$(mktemp -d -t poedeck-checkout-XXXXXXXX) || return 1
    if ! git clone --quiet --depth=1 --single-branch --no-tags --branch main -- "$repository" "$POEDECK_CHECKOUT_DIR" ||
       ! POEDECK_CHECKOUT_COMMIT=$(git -C "$POEDECK_CHECKOUT_DIR" rev-parse HEAD) ||
       ! bash -n "$POEDECK_CHECKOUT_DIR/install.sh"; then
        poedeck_checkout_cleanup
        return 1
    fi
}

poedeck_install_latest() {
    local dry_run=false
    if [[ "${1:-}" == --dry-run ]]; then dry_run=true; shift; fi
    poedeck_prepare_checkout || return 1
    if [[ "$dry_run" == true ]]; then
        printf 'Verified PoeDeck main at %s. Dry run; installer not executed.\n' "$POEDECK_CHECKOUT_COMMIT"
        return 0
    fi
    printf 'Installing PoeDeck main at %s\n' "$POEDECK_CHECKOUT_COMMIT"
    local -a command=(bash "$POEDECK_CHECKOUT_DIR/install.sh" "$@")
    if [[ -t 0 && -t 1 && -n "${POEDEPLOY_LOG:-}" ]] && command -v script >/dev/null; then
        # Keep the installer on a terminal while recording its output for PoeDeploy.
        local terminal_command
        printf -v terminal_command '%q ' "${command[@]}"
        SHELL=/bin/bash script --quiet --return --flush --append --command "$terminal_command" --log-out "$POEDEPLOY_LOG"
    elif [[ -t 0 && -t 1 ]]; then
        "${command[@]}"
    elif [[ -n "${POEDEPLOY_LOG:-}" ]]; then
        "${command[@]}" 2>&1 | tee -a -- "$POEDEPLOY_LOG"
        return "${PIPESTATUS[0]}"
    elif [[ ! -t 0 ]] && { true </dev/tty; } 2>/dev/null; then
        "${command[@]}" </dev/tty
    else
        "${command[@]}"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    set -euo pipefail
    trap poedeck_checkout_cleanup EXIT
    poedeck_install_latest "$@"
fi
