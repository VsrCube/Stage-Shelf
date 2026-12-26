#!/bin/bash
# Apply or remove just Stage Shelf's Plasma desktop action for this user.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
unit=plasma-plasmashell.service
drop="$HOME/.config/systemd/user/$unit.d/stage-shelf.conf"
plugins="$HOME/.local/lib/stage-shelf/plugins"
file=plasma/containmentactions/local.stageshelf.reveal.so
state="$HOME/.local/state/stage-shelf"
config=plasma-org.kde.plasma.desktop-appletsrc
key=(--file "$config" --group ActionPlugins --group 0 --key 'LeftButton;NoModifier')
action=local.stageshelf.reveal
current=$(kreadconfig6 "${key[@]}")
setting=$(printf '[Service]\nEnvironment="QT_PLUGIN_PATH=%s"\n' "$plugins")
if [[ -e $drop && $(cat "$drop") != "$setting" ]]; then
    echo "Unexpected service drop-in. No changes made." >&2
    exit 1
fi
systemctl --user is-active --quiet "$unit"
function restoreDesktopAction() {
    trap - ERR
    if [[ -z $current && $(kreadconfig6 "${key[@]}") == "$action" ]]; then
        kwriteconfig6 "${key[@]}" --delete
    fi
    if [[ -e $drop && ! $hadDrop ]] && [[ $(cat "$drop") == "$setting" ]]; then mv "$drop" "$drop.disabled"; fi
    systemctl --user daemon-reload
    systemctl --user start "$unit"
    exit 1
}
hadDrop=""
if [[ -e $drop ]]; then hadDrop=yes; fi
case "${1:-}" in
    install)
        [[ -z $current || $current == "$action" ]] || { echo "Left click already assigned" >&2; exit 1; }
        if systemctl --user show-environment | grep '^QT_PLUGIN_PATH=.' >/dev/null; then
            echo "Preserve existing Qt plugin path before installing" >&2
            exit 1
        fi
        test -s "build/$file"
        install -d -m 700 "$plugins" "$state"
        cp -p "$HOME/.config/$config" "$state/plasma-before-$(date +%Y%m%d-%H%M%S).cfg"
        install -D -m 755 "build/$file" "$plugins/$file"
        mkdir -p "$(dirname "$drop")"
        trap restoreDesktopAction ERR
        printf '%s\n' "$setting" >"$drop"
        kwriteconfig6 "${key[@]}" "$action"
        ;;
    remove)
        if [[ $current == "$action" ]]; then kwriteconfig6 "${key[@]}" --delete; fi
        if [[ -f $drop ]]; then mv "$drop" "$drop.disabled"; fi
        ;;
    *) echo 'Use install or remove' >&2; exit 2 ;;
esac
systemctl --user daemon-reload
systemctl --user restart "$unit"
sleep 3
systemctl --user is-active "$unit"
if [[ $1 == install ]]; then
    test "$(kreadconfig6 "${key[@]}")" = "$action"
    systemctl --user show "$unit" -p DropInPaths
fi
