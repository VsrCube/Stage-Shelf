#!/bin/bash
# Restore the laptop's original Squash default. Leave Stage Shelf installed.
set -eu
kwriteconfig6 --file kwinrc --group Plugins --key stage-shelf-motionEnabled --type bool false
kwriteconfig6 --file kwinrc --group Plugins --key squashEnabled --delete
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect stage-shelf-motion || true
qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure
sleep 1
if [[ $(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded squash) != true ]]; then
    qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect squash
fi
