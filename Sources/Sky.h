#pragma once
#import <CoreGraphics/CoreGraphics.h>

// Uses the first seven cells of the 2×4 Scenes.png sheet. Caller owns the result.
CGImageRef WACreateSky(CGImageRef sheet, int place, int hour) CF_RETURNS_RETAINED;
