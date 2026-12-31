#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bundle=build/WaifuAudio.component
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
plutil -lint Info.plist
# Remove only generated backgrounds left by builds through 2.0.1.
hours="$bundle/Contents/Resources/Hours"
if [[ -d "$hours" && ! -L "$hours" ]]; then
    for place in {0..6}; do
        for hour in {0..23}; do
            rm -f "$hours/$place-$hour.png"
        done
    done
    rmdir "$hours"
fi
test ! -e "$hours"
cp Info.plist "$bundle/Contents/"
mkdir -p "$bundle/Contents/Resources/Fonts"
cp Assets/Fonts/* "$bundle/Contents/Resources/Fonts/"
cp Assets/Portraits.png Assets/Scenes.png Assets/Motion.png Assets/{Kuudere,Tsundere,Yandere}.png "$bundle/Contents/Resources/"
clang++ -std=c++17 -O3 -arch arm64 -mmacosx-version-min=13.0 -fobjc-arc -bundle Sources/*.cpp Sources/*.mm -framework AppKit -framework CoreText -framework AudioToolbox -framework AudioUnit -framework CoreAudio -o "$bundle/Contents/MacOS/WaifuAudio"
codesign -fs - "$bundle"
codesign --verify --strict "$bundle"
