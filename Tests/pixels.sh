#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The standalone art renderer looks up its resources through NSBundle.mainBundle.
contents=build/PixelTests.bundle/Contents
mkdir -p "$contents/MacOS" "$contents/Resources"
cp Assets/{Motion,Portraits,Scenes,Kuudere,Tsundere,Yandere}.png "$contents/Resources/"
clang++ -std=c++17 -O2 -fobjc-arc Tests/Pixels.mm Sources/Art.mm Sources/Sky.mm Sources/Icons.mm -framework AppKit -o "$contents/MacOS/PixelTests"
"$contents/MacOS/PixelTests"
if [[ ${1:-} == --motion ]]; then
    clang++ -std=c++17 -O2 -fobjc-arc Tests/MotionPreview.mm Sources/Art.mm Sources/Sky.mm -framework AppKit -framework ImageIO -o "$contents/MacOS/MotionPreview"
    "$contents/MacOS/MotionPreview"
fi
