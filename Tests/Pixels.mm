#import "../Sources/Icons.h"
#import "../Sources/Art.h"
#include "Check.hpp"
#import "../Sources/Sky.h"
#include <set>
#include <vector>
#include <chrono>
#include <mach/mach.h>
static void saveImage(NSImage* image, NSString* name, int width, int height) {
    CHECK(image && image.size.width==width && image.size.height==height);
    CGImageRef cg = [image CGImageForProposedRect:nullptr context:nil hints:nil];
    CHECK(cg && CGImageGetWidth(cg)==width && CGImageGetHeight(cg)==height);
    NSBitmapImageRep* rep=[[NSBitmapImageRep alloc] initWithCGImage:cg];
    NSData* png=[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    CHECK([png writeToFile:[@"build/" stringByAppendingString:name] atomically:YES]);
}
int main(){@autoreleasepool {
    [NSApplication sharedApplication];
    for(int i=0;i<9;i++) {
        saveImage(WAIcon(i),[NSString stringWithFormat:@"icon%d.png",i],i<7?64:16,i<7?32:16);
    }
    CHECK(!WAIcon(-1) && !WAIcon(9));
    NSBitmapImageRep* sheet=[[NSBitmapImageRep alloc] initWithData:[NSData dataWithContentsOfURL:
        [NSBundle.mainBundle URLForResource:@"Scenes" withExtension:@"png"]]];
    CHECK(sheet.CGImage);
    auto hashRegion=[](NSBitmapImageRep* rep,int x,int y,int w,int h) {
        uint64_t hash=0;
        CHECK(rep.bitsPerPixel==32);
        for(int row=y;row<y+h;++row) for(int col=x;col<x+w;++col)
            for(int c=0;c<3;c++) hash=hash*131+rep.bitmapData[row*rep.bytesPerRow+col*4+c];
        return hash;
    };
    auto residentBytes=[]() -> uint64_t {
        mach_task_basic_info_data_t info{};
        mach_msg_type_number_t count=MACH_TASK_BASIC_INFO_COUNT;
        CHECK(task_info(mach_task_self(),MACH_TASK_BASIC_INFO,(task_info_t)&info,&count)==KERN_SUCCESS);
        return info.resident_size;
    };
    const auto memoryBefore=residentBytes();
    double totalMilliseconds=0, maxMilliseconds=0;
    for(int place=0;place<7;place++) {
        std::set<uint64_t> distinct, details;
        std::vector<unsigned char> first, previous;
        double adjacentTotal=0, wrapDifference=0, dayNightDifference=0;
        auto difference=[](const std::vector<unsigned char>& a,const std::vector<unsigned char>& b) {
            CHECK(a.size()==b.size() && !a.empty());
            uint64_t sum=0;
            for(size_t i=0;i<a.size();i++) sum+=std::abs(int(a[i])-int(b[i]));
            return double(sum)/a.size();
        };
        auto space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        auto atlas=CGBitmapContextCreate(nullptr,1280,900,8,1280*4,space,kCGImageAlphaNoneSkipLast);
        CGColorSpaceRelease(space);
        CHECK(atlas);
        CGContextSetInterpolationQuality(atlas,kCGInterpolationNone);
        for(int hour=0;hour<24;hour++) @autoreleasepool {
            const auto started=std::chrono::steady_clock::now();
            auto sky=WACreateSky(sheet.CGImage,place,hour);
            const double ms=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-started).count();
            totalMilliseconds+=ms;
            maxMilliseconds=std::max(maxMilliseconds,ms);
            CHECK(sky && CGImageGetWidth(sky)==640 && CGImageGetHeight(sky)==300);
            auto bitmap=[[NSBitmapImageRep alloc] initWithCGImage:sky];
            CHECK(bitmap.bitsPerPixel==32);
            std::vector<unsigned char> rgb;
            rgb.reserve(640*300*3);
            for(int y=0;y<300;y++) for(int x=0;x<640;x++) {
                auto p=bitmap.bitmapData+y*bitmap.bytesPerRow+x*4;
                rgb.insert(rgb.end(),p,p+3);
            }
            if(hour==0) first=rgb;
            if(hour>0) adjacentTotal+=difference(previous,rgb);
            if(hour==23) wrapDifference=difference(rgb,first);
            if(hour==12) dayNightDifference=difference(first,rgb);
            previous=std::move(rgb);
            distinct.insert(hashRegion(bitmap,0,0,640,300));
            if(place==0) details.insert(hashRegion(bitmap,602,39,32,32));
            if(place==4) details.insert(hashRegion(bitmap,50,200,490,40));
            CGContextDrawImage(atlas,CGRectMake(hour%4*320,(5-hour/4)*150,320,150),sky);
            CGImageRelease(sky);
        }
        CHECK(distinct.size()==24);
        CHECK(dayNightDifference>0 && wrapDifference>0);
        NSLog(@"장소 %d: 낮/밤 평균 채널 차이 %.3f, 인접 시간 평균 %.3f, 23→0 %.3f (0~255)",
              place,dayNightDifference,adjacentTotal/23,wrapDifference);
        if(place==0 || place==4) CHECK(details.size()>=12);
        auto sheetImage=CGBitmapContextCreateImage(atlas);
        saveImage([[NSImage alloc] initWithCGImage:sheetImage size:NSMakeSize(1280,900)],
            [NSString stringWithFormat:@"hours-%d.png",place],1280,900);
        CGImageRelease(sheetImage);
        CGContextRelease(atlas);
    }
    NSLog(@"168회 배경 합성 평균 %.3f ms, 최대 %.3f ms; 프로세스 상주 메모리 시작 %llu, 종료 %llu 바이트 (테스트 이미지 및 임시 버퍼 포함)",
          totalMilliseconds/168,maxMilliseconds,(unsigned long long)memoryBefore,(unsigned long long)residentBytes());
    NSLog(@"7개 장소에서 각각 24개 배경과 교실 시계·해변 수면의 변화 확인");
    for(int c=0;c<4;c++) @autoreleasepool {
        auto frame=[&](bool blink,bool pin,float motion){
            return WAScene(0,12.f/23,0,0,.5f,motion,0,blink,c,pin);
        };
        auto normal=frame(false,false,0);
        CHECK(![[normal TIFFRepresentation] isEqualToData:[frame(true,false,0) TIFFRepresentation]]);
        CHECK(![[normal TIFFRepresentation] isEqualToData:[frame(false,true,0) TIFFRepresentation]]);
        saveImage(normal,[NSString stringWithFormat:@"cast%d.png",c],640,300);
        saveImage(frame(false,true,-1),[NSString stringWithFormat:@"walk%d.png",c],640,300);
    }
    for(int i=0;i<7;++i) {
        const float motion=i<3?-1:i<6?1:0;
        const float pan=i<3?0.3f-i*.08f:i<6?0.5f+(i-3)*.08f:0.5f;
        saveImage(WAScene(0,12.f/23,0,0,pan,motion,0,i==6),[NSString stringWithFormat:@"motion%d.png",i],640,300);
    }
    saveImage(WAScene(0,12.f/23,0,0,.5f,0,0,false),@"idle.png",640,300);
    saveImage(WAScene(0,12.f/23,0,0,.5f,0,1,false),@"breath.png",640,300);
    auto imageBytes=[](float idle,bool blink) {
        NSImage* image=WAScene(0,12.f/23,0,0,.5f,0,idle,blink);
        auto bitmap=[[NSBitmapImageRep alloc] initWithCGImage:[image CGImageForProposedRect:nullptr context:nil hints:nil]];
        CHECK(bitmap.bitsPerPixel==32);
        return bitmap;
    };
    auto opened=imageBytes(0,false),closed=imageBytes(0,true),raised=imageBytes(1,false);
    int eyes=0,breathing=0;
    for(int y=0;y<300;y++)for(int x=0;x<640;x++){
        auto pixel=[&](NSBitmapImageRep *rep){return rep.bitmapData+y*rep.bytesPerRow+x*4;};
        if(memcmp(pixel(opened),pixel(closed),3)){
            CHECK(y>65 && y<140 && x>240 && x<420);
            ++eyes;
        }
        if(memcmp(pixel(opened),pixel(raised),3))++breathing;
    }
    CHECK(eyes>50 && breathing>1000);
    auto face=[&](float warmth) {
        auto image=WAScene(0,12.f/23,warmth,0,.5f,1,0,false);
        return [image TIFFRepresentation];
    };
    CHECK(![face(0) isEqualToData:face(1)]);
    NSLog(@"눈 깜박임 %d픽셀, 호흡 %d픽셀 변화",eyes,breathing);
    NSLog(@"장면과 아이콘의 픽셀 크기 검사 통과");
}}
