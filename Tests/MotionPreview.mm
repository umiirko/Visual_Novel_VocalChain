#import "../Sources/Art.h"
#import <ImageIO/ImageIO.h>
#include "Check.hpp"
#include <cmath>
int main(){@autoreleasepool{
    [NSApplication sharedApplication];
    NSURL* path=[NSURL fileURLWithPath:@"build/movement.gif"];
    constexpr int frames=225;
    auto output=CGImageDestinationCreateWithURL((__bridge CFURLRef)path,CFSTR("com.compuserve.gif"),frames,nullptr);
    CHECK(output);
    CGImageDestinationSetProperties(output,(__bridge CFDictionaryRef)@{(id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFLoopCount:@0}});
    for(int i=0;i<frames;i++) @autoreleasepool{
        double t=i*.04;
        float pan=.5,motion=0;
        auto walk=[&](double start,double end,float origin,float target){
            if(t<start)return;
            if(t>=end){pan=target;motion=0;return;}
            double x=(t-start)/(end-start);
            pan=origin+(target-origin)*x*x*(3-2*x);
            motion=x==0?0:target>origin?1:-1;
        };
        walk(.8,2.48,.5,.90);
        walk(2.96,6.40,.90,.10);
        walk(6.84,8.52,.10,.5);
        NSImage *scene=WAScene(0,12.f/23,0,0,pan,motion,.5-.5*cos(t*2*M_PI/2.4),(i>=9 && i<12)||(i>=164 && i<167));
        auto frame=[scene CGImageForProposedRect:nullptr context:nil hints:nil];
        CHECK(frame && CGImageGetWidth(frame)==640 && CGImageGetHeight(frame)==300);
        CGImageDestinationAddImage(output,frame,(__bridge CFDictionaryRef)@{(id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFDelayTime:@0.04}});
    }
    CHECK(CGImageDestinationFinalize(output));
    CFRelease(output);
}}
