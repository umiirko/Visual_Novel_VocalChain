#pragma once
#import <AppKit/AppKit.h>
// Opaque 640×300 scene. Time, warmth, hug, pan, and idle are in [0, 1].
// Motion is signed screen velocity in [-1, 1]; zero selects the idle pose.
NSImage* WAScene(int place, float time, float warmth, float hug, float pan,
                 float motion, float idle, bool blink, int character=3, bool pin=false);

inline float WACastScale(int n) { return n==2?1.f:n==3?.96f:.9f; }
inline float WACastX(int n,float pan) {
    const float inset=n==2?155:n==3?108:83;
    return inset+(640-2*inset)*pan;
}
// 논리 픽셀 화면의 다중 캐릭터 장면.
NSImage* WAMultiScene(int place, float time, const float* warmth, const float* hug,
                      const float* pan, const bool* pin, const int* characters, int count,
                      float idle, unsigned blinkMask);
