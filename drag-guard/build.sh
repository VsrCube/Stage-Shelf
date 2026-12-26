#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
/usr/lib/qt6/moc main.cpp -o build/main.moc
g++ -fPIC -O2 -Wall -std=c++20 -Ibuild main.cpp -lLayerShellQtInterface $(pkg-config --cflags --libs Qt6Widgets Qt6DBus) -o build/stage-shelf-drag-guard
