#!/usr/bin/env bash

case "${1:-}" in
    menu)
        launcher="$HOME/.local/bin/ml4w-powermenu"
        if "$launcher" toggle >/dev/null 2>&1; then
            exit 0
        fi
        "$launcher" start >/dev/null 2>&1 &
        for attempt in {1..30}; do
            sleep 0.2
            if "$launcher" open >/dev/null 2>&1; then
                exit 0
            fi
        done
        message='QuickShell could not open the ML4W power menu.'
        ;;
    reboot|poweroff)
        if message=$(systemctl "$1" 2>&1); then
            exit 0
        fi
        message=${message:-"systemctl $1 failed."}
        ;;
    *)
        exit 2
        ;;
esac

printf '%s\n' "$message" >&2
notify-send --urgency=critical 'ML4W power menu' "$message" || true
exit 1
