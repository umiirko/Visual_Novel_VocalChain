#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
compiler=(clang++ -std=c++17 -O3 -arch arm64 -mmacosx-version-min=13.0 -ISources)
for test in Tone Space Game Pitch ADT; do
    "${compiler[@]}" "Tests/$test.cpp" Sources/*.cpp -o "build/$test-test"
    "build/$test-test"
done
for test in Register Host; do
    "${compiler[@]}" -fobjc-arc "Tests/$test.mm" Sources/Unit.mm Sources/Tone.cpp Sources/Space.cpp Sources/Pitch.cpp \
        -framework Foundation -framework AudioToolbox -framework AudioUnit -framework CoreAudio -o "build/$test-test"
    if [[ $test == Host && ${1:-} == --local ]]; then
        WA_LOCAL=1 build/Host-test
    else
        "build/$test-test"
    fi
done
if [[ ${1:-} == --local ]]; then
    codesign --verify --strict build/WaifuAudio.component
    "${compiler[@]}" -fobjc-arc Tests/Preview.mm -framework AppKit -framework AudioToolbox -o build/preview
    WA_LOCAL=1 build/preview
    "${compiler[@]}" -fobjc-arc Tests/Grid.mm -framework AppKit -o build/grid
    build/grid build/grid-2x.png 2 0 0 build/grid-1x.png
fi
if [[ ${1:-} == --installed ]]; then
    auval -strict -v aufx WfA1 Wafu
    WA_TEST_INSTALLED=1 build/Host-test
    "${compiler[@]}" -fobjc-arc Tests/Preview.mm -framework AppKit -framework AudioToolbox -o build/preview
    build/preview
fi
