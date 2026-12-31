#pragma once
#import <AppKit/AppKit.h>
// Opaque 640×300 scene. Time, warmth, hug, pan, and idle are in [0, 1].
// Motion is signed screen velocity in [-1, 1]; zero selects the idle pose.
NSImage* WAScene(int place, float time, float warmth, float hug, float pan,
                 float motion, float idle, bool blink, int character=3, bool pin=false);
