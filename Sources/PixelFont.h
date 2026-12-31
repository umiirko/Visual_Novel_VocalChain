#pragma once
#import <AppKit/AppKit.h>

// Coordinates use the current AppKit context. Text is drawn on a 12 px grid.
FOUNDATION_EXPORT NSSize WAPixelFontMeasure(NSString *text, int language);
FOUNDATION_EXPORT BOOL WAPixelFontContains(NSString *text, int language);
FOUNDATION_EXPORT void WAPixelFontDraw(NSString *text, NSRect rect, NSColor *color,
                                        int language, BOOL wraps);
