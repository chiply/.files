#!/bin/bash
# Look up every formula and cask of the Brewfile, installing nothing: fail
# on a name Homebrew does not know or has disabled, warn on a deprecated one.
# Third-party taps have to be tapped and trusted already (bootstrap.sh does).
set -uo pipefail

brewfile="${1:-$(cd "$(dirname "$0")/.." && pwd)/files/.config/Brewfile}"
export HOMEBREW_NO_AUTO_UPDATE=1
unset DOTFILES_CI_FAST HOMEBREW_DOTFILES_CI_FAST # the whole list
status=0

for kind in formula cask; do
    names=$(brew bundle list "--$kind" --file="$brewfile") || exit 1
    [ -n "$names" ] || { echo "no $kind in $brewfile" >&2; exit 1; }
    # All in one go; one by one only to say which name is wrong.
    # shellcheck disable=SC2086
    if ! json=$(brew info --json=v2 "--$kind" $names 2>/dev/null); then
        for name in $names; do
            error=$(brew info --json=v2 "--$kind" "$name" 2>&1 >/dev/null) ||
                echo "$kind $name: $error" >&2
        done
        status=1
        continue
    fi
    list='(.formulae + .casks)[] | (.full_name? // .full_token) as $n'
    disabled=$(jq -r "$list | select(.disabled) | \$n" <<<"$json")
    deprecated=$(jq -r "$list | select(.deprecated and (.disabled | not)) | \$n" <<<"$json")
    [ -z "$deprecated" ] || echo "deprecated ($kind):" $deprecated
    if [ -n "$disabled" ]; then echo "disabled ($kind):" $disabled >&2; status=1; fi
    echo "$(wc -w <<<"$names" | tr -d ' ') $kind names looked up"
done
exit $status
