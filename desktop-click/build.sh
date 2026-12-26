#!/bin/bash
set -eu
cd "$(dirname "$0")"
out=build/plasma/containmentactions
mkdir -p "$out"
flags="$(pkg-config --cflags Qt6Widgets Qt6DBus KF6CoreAddons) -I/usr/include/Plasma"
/usr/lib/qt6/moc $flags reveal.cpp -o build/reveal.moc
g++ -shared -std=c++20 -Wl,-z,defs -fPIC -O2 $flags -Ibuild reveal.cpp -o "$out/local.stageshelf.reveal.so" -lPlasma $(pkg-config --libs Qt6Widgets Qt6DBus KF6CoreAddons)
