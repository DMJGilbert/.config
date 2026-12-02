#!/usr/bin/env bash
set -uo pipefail

# nixpkgs installs ifstat as `ifstat-legacy`. sketchybar's PATH may not include
# the home-manager profile, so its absolute path is tried too; plain `ifstat`
# covers a Homebrew install.
IFSTAT=""
for candidate in ifstat-legacy "/etc/profiles/per-user/${USER:-$(id -un)}/bin/ifstat-legacy" ifstat /opt/homebrew/bin/ifstat; do
    if command -v "$candidate" >/dev/null 2>&1; then
        IFSTAT="$candidate"
        break
    fi
done

DOWN=""
UP=""
if [ -n "$IFSTAT" ]; then
    UPDOWN=$("$IFSTAT" -i en0 -b 0.1 1 2>/dev/null | tail -n1) || UPDOWN=""
    read -r DOWN UP _ <<<"${UPDOWN:-}"
fi

# Drop any fractional part, then fall back to 0. Previously an empty or failed
# ifstat left these unset and `[ "$DOWN" -gt 999 ]` aborted with
# "integer expression expected".
DOWN="${DOWN%%.*}"
UP="${UP%%.*}"
[[ "$DOWN" =~ ^[0-9]+$ ]] || DOWN=0
[[ "$UP" =~ ^[0-9]+$ ]] || UP=0

format_rate() {
    if [ "$1" -gt 999 ]; then
        awk -v v="$1" 'BEGIN { printf "%03.0f Mbps", v / 1000 }'
    else
        awk -v v="$1" 'BEGIN { printf "%03.0f kbps", v }'
    fi
}

highlight() {
    if [ "$1" -gt 0 ]; then echo "on"; else echo "off"; fi
}

sketchybar -m \
    --set network_down label=" $(format_rate "$DOWN")" icon.highlight="$(highlight "$DOWN")" \
    --set network_up label=" $(format_rate "$UP")" icon.highlight="$(highlight "$UP")"
