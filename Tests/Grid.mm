#import <AppKit/AppKit.h>
#include "Check.hpp"
#include <cstdio>
#include <cstdlib>
#include <cstring>

// Check a physical-pixel screenshot, including the grid origin and letterbox.
// Usage: Grid image.png scale originX originY [reference-1x.png]
int main(int argc, const char** argv) { @autoreleasepool {
    if (argc != 5 && argc != 6) {
        std::fprintf(stderr, "사용법: Grid 이미지 배율 시작X 시작Y [1배_기준이미지]\n");
        return 2;
    }
    const int scale = std::atoi(argv[2]), ox = std::atoi(argv[3]), oy = std::atoi(argv[4]);
    CHECK(scale >= 1 && ox >= 0 && oy >= 0);
    auto read = [](const char* path) -> NSBitmapImageRep* {
        NSData* data = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:path]];
        auto rep = [[NSBitmapImageRep alloc] initWithData:data];
        CHECK(rep && rep.pixelsWide > 0 && rep.pixelsHigh > 0);
        return rep;
    };
    NSBitmapImageRep* image = read(argv[1]);
    CHECK(image.pixelsWide >= ox + 640 * scale && image.pixelsHigh >= oy + 480 * scale);
    NSBitmapImageRep* reference = argc == 6 ? read(argv[5]) : nil;
    if (reference) CHECK(reference.pixelsWide == 640 && reference.pixelsHigh == 480);
    long mismatchedBlocks = 0, mismatchedReference = 0;
    for (int y = 0; y < 480; ++y) for (int x = 0; x < 640; ++x) {
        NSColor* base = [[image colorAtX:ox + x*scale y:oy + y*scale]
                         colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        CHECK(base);
        CGFloat first[4]; [base getRed:&first[0] green:&first[1] blue:&first[2] alpha:&first[3]];
        auto same = [&](NSColor* color) {
            color = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            CHECK(color);
            CGFloat v[4]; [color getRed:&v[0] green:&v[1] blue:&v[2] alpha:&v[3]];
            for (int c = 0; c < 4; ++c) if (std::abs(first[c] - v[c]) > 1.0/255.0) return false;
            return true;
        };
        bool block = true;
        for (int dy = 0; dy < scale; ++dy) for (int dx = 0; dx < scale; ++dx)
            if (!same([image colorAtX:ox+x*scale+dx y:oy+y*scale+dy])) block = false;
        if (!block) ++mismatchedBlocks;
        if (reference && !same([reference colorAtX:x y:y])) ++mismatchedReference;
    }
    std::printf("격자가 깨진 논리 픽셀: %ld / 307200, 1배 기준과 다른 픽셀: %ld\n",
                mismatchedBlocks, mismatchedReference);
    return mismatchedBlocks || mismatchedReference ? 1 : 0;
} }
