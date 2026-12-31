#import <AppKit/AppKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <AudioToolbox/AUCocoaUIView.h>
#include "Check.hpp"
#include <dlfcn.h>
#include <cstdlib>
#include <initializer_list>
@interface ClockDelta : NSObject
@property CGFloat scrollingDeltaY;
@property NSEventPhase phase;
@end
@implementation ClockDelta
- (BOOL)hasPreciseScrollingDeltas { return YES; }
- (NSEventPhase)momentumPhase { return NSEventPhaseNone; }
@end
NSButton* findButton(NSView *v,NSString *title){
 if(v.hidden)return nil;
 if([v isKindOfClass:NSButton.class] && [((NSButton*)v).title isEqual:title])return (NSButton*)v;
 for(NSView *child in v.subviews)if(auto b=findButton(child,title))return b;
 return nil;
}
NSButton* findTag(NSView* v,NSInteger tag) {
 if(v.hidden || v.isAccessibilityHidden) return nil;
 if([v isKindOfClass:NSButton.class] && ((NSButton*)v).tag==tag) return (NSButton*)v;
 for(NSView* child in v.subviews) if(auto button=findTag(child,tag)) return button;
 return nil;
}
// Hit-test through the entire view hierarchy; performClick alone bypasses mapping.
void validateHitTargets(NSView* root, NSView* parent) {
 for (NSView* child in parent.subviews) {
   // Modal panels intentionally hide background controls from accessibility and hit testing.
   if (child.hidden || child.isAccessibilityHidden) continue;
   if ([child isKindOfClass:NSButton.class] && ((NSButton*)child).enabled) {
     NSPoint center = [child convertPoint:NSMakePoint(NSMidX(child.bounds), NSMidY(child.bounds)) toView:root];
     NSPoint inParent = [root convertPoint:center toView:root.superview];
     NSView* target = [root hitTest:inParent];
     if (!(target == child || [target isDescendantOf:child]))
       NSLog(@"좌표 적중 실패: %@ (%.1f, %.1f), 결과 %@", ((NSButton*)child).title, center.x, center.y, target);
     CHECK(target == child || [target isDescendantOf:child]);
   }
   validateHitTargets(root, child);
 }
}
void validateLayout(NSView* v,NSString* __strong& face) {
 for(NSView *child in v.subviews){
   if(child.hidden)continue;
   NSRect f=child.frame;
   CHECK(NSContainsRect(v.bounds,f));
   CHECK(NSEqualRects(NSIntegralRect(f),f));
   if([child isKindOfClass:NSControl.class]){
     NSFont* font=((NSControl*)child).font;
     if(font){
        if(!face)face=font.fontName;
        CHECK([face isEqual:font.fontName]);
        CHECK(font.pointSize==round(font.pointSize));
     }
   }
   validateLayout(child,face);
 }
}
int main(){ @autoreleasepool {
 [NSApplication sharedApplication];
 AudioComponentDescription d={'aufx','WfA1','Wafu',0,0};
 AudioComponent c=nullptr;
 if(std::getenv("WA_LOCAL")) {
   void* binary=dlopen("build/WaifuAudio.component/Contents/MacOS/WaifuAudio",RTLD_NOW|RTLD_LOCAL);
   CHECK(binary);
   auto factory=reinterpret_cast<AudioComponentFactoryFunction>(dlsym(binary,"WaifuFactory"));
   CHECK(factory);
   c=AudioComponentRegister(&d,CFSTR("Visual Novel VocalChain: Local Preview"),196608,factory);
 } else c=AudioComponentFindNext(nullptr,&d);
 CHECK(c);
 AudioUnit u=nullptr; CHECK(!AudioComponentInstanceNew(c,&u)); CHECK(!AudioUnitInitialize(u));
 AudioUnitCocoaViewInfo info={}; UInt32 size=sizeof info;
 CHECK(!AudioUnitGetProperty(u,kAudioUnitProperty_CocoaUI,0,0,&info,&size));
 NSBundle *bundle=[NSBundle bundleWithURL:(__bridge_transfer NSURL*)info.mCocoaAUViewBundleLocation];
 NSString *name=(__bridge_transfer NSString*)info.mCocoaAUViewClass[0];
 CHECK([bundle load]);
 id<AUCocoaUIBase> factory=[NSClassFromString(name) new]; CHECK(factory);
 NSView *v=[factory uiViewForAudioUnit:u withSize:NSZeroSize]; CHECK(v);
 NSString* face=nil;
 NSWindow *w=[[NSWindow alloc] initWithContentRect:v.bounds styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
 w.contentView=v;
 CHECK(v.bounds.size.width==640 && v.bounds.size.height==480);
 // Exercise whole and fractional host sizes through AppKit's coordinate conversion.
 for (NSValue* size in @[[NSValue valueWithSize:NSMakeSize(640,480)],
                          [NSValue valueWithSize:NSMakeSize(800,600)],
                          [NSValue valueWithSize:NSMakeSize(1280,960)]]) {
    [w setContentSize:size.sizeValue];
    [v layoutSubtreeIfNeeded];
    validateHitTargets(v,v);
 }
 [w setContentSize:NSMakeSize(640,480)];
 [v layoutSubtreeIfNeeded];
 auto capture=[&](NSString *file) {
    [v displayIfNeeded];
    face=nil;
    validateLayout(v,face);
    validateHitTargets(v,v);
    auto rep=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil pixelsWide:640 pixelsHigh:480 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    CHECK(rep && rep.pixelsWide==640 && rep.pixelsHigh==480);
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    CHECK(([[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"build/%@.png",file] atomically:YES]));
 };
 capture(@"grid-1x");
 auto twice=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil pixelsWide:1280 pixelsHigh:960 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
 twice.size=v.bounds.size;
 [v cacheDisplayInRect:v.bounds toBitmapImageRep:twice];
 CHECK([[twice representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@"build/grid-2x.png" atomically:YES]);
 NSLog(@"화면 배율 %.1f",w.backingScaleFactor);
 for(int i=-1;i<18;i++){
  if(i==14 || i==15 || i==16 || i==17){
    NSArray *steps=@[@[@"장소 이동"],@[@"성당"],@[@"자세히 보기"],@[@"닫기",@"설정"]];
    for(NSString *title in steps[i-14]){
     NSButton *b=findButton(v,title); CHECK(b && b.enabled); [b performClick:nil];
    }
  }else if(i>=0){for(int j=0;j<5;j++){
    float a[]={i==9?1.f:0.f,float(i%2)*12.f/23,float(i%4)/3,i/2.f,float(i%3)/2};
    if(j==3)a[j]=i/2;
    CHECK(!AudioUnitSetParameter(u,j,0,0,a[j],0));
  }}
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
  capture([NSString stringWithFormat:@"scene%d",i]);
 }
 auto click=[&](NSString *title){
   NSButton *b=findButton(v,title);if(!b || !b.enabled) NSLog(@"선택 불가 %@",title); CHECK(b && b.enabled);[b performClick:nil];
 };
 auto check=[&](unsigned id,float expected){
   float x=0;CHECK(!AudioUnitGetParameter(u,id,0,0,&x));CHECK(fabs(x-expected)<.001);
 };
 check(5,2);click(@"1초");check(5,1);click(@"닫기");
 NSButton* clock=findButton(v,@"시간 변경");
 auto pointer=[&](NSEventType type,int dy){
   NSPoint pt=[clock convertPoint:NSMakePoint(30,16) toView:nil];
   pt.y+=dy;
   NSEvent* e=[NSEvent mouseEventWithType:type location:pt modifierFlags:0 timestamp:0
       windowNumber:v.window.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
   if(type==NSEventTypeLeftMouseDown) [clock mouseDown:e];
   else if(type==NSEventTypeLeftMouseUp) [clock mouseUp:e];
   else [clock mouseDragged:e];
 };
 click(@"시간 변경");
 pointer(NSEventTypeLeftMouseDown,0);pointer(NSEventTypeLeftMouseUp,0);
 CHECK(!findButton(v,@"00:00") && !findButton(v,@"닫기"));check(1,12.f/23);capture(@"clock");
 pointer(NSEventTypeLeftMouseDown,0);pointer(NSEventTypeLeftMouseDragged,15);check(1,12.f/23);
 pointer(NSEventTypeLeftMouseDragged,176);check(1,1);
 pointer(NSEventTypeLeftMouseDragged,192);check(1,0);
 pointer(NSEventTypeLeftMouseDragged,176);check(1,1);
 pointer(NSEventTypeLeftMouseUp,176);pointer(NSEventTypeLeftMouseDragged,0);check(1,1);
 check(8,3);check(4,.5);
 ClockDelta* deltaEvent=[ClockDelta new];
 auto precise=[&](CGFloat y,NSEventPhase phase){
   deltaEvent.scrollingDeltaY=y;deltaEvent.phase=phase;[clock scrollWheel:(NSEvent*)deltaEvent];
 };
 precise(8,NSEventPhaseBegan);check(1,1);precise(8,NSEventPhaseChanged);check(1,0);
 precise(-10,NSEventPhaseChanged);precise(0,NSEventPhaseCancelled);
 precise(-8,NSEventPhaseChanged);check(1,0);precise(-8,NSEventPhaseChanged);check(1,1);
 auto scroll=[&](int ticks){
   CGEventRef cg=CGEventCreateScrollWheelEvent(nullptr,kCGScrollEventUnitLine,1,ticks);
   CHECK(cg);
   [findButton(v,@"시간 변경") scrollWheel:[NSEvent eventWithCGEvent:cg]];
   CFRelease(cg);
 };
 scroll(1);check(1,0);scroll(-1);check(1,1);
 click(@"자세히 보기");capture(@"time-detail");click(@"닫기");
 pointer(NSEventTypeLeftMouseDown,0);pointer(NSEventTypeLeftMouseDragged,-176);pointer(NSEventTypeLeftMouseUp,-176);check(1,12.f/23);
 int placeIndex=0;
 for(NSString* place in @[@"교실",@"체육관",@"방",@"수영장",@"해변",@"성당",@"육교"]) {
    click(@"장소 이동"); click(place); check(3,placeIndex++);
    for(int hour=0;hour<24;++hour) {
        scroll(1);check(1,((hour+13)%24)/23.f);
    }
 }
 NSLog(@"장소 7개와 시계 168회 순환 확인");
 click(@"꼭 안기");check(0,1);click(@"풀기");check(0,0);
 click(@"칭찬하기");check(2,1.f/3+.25);click(@"진정시키기");check(2,1.f/3);
 CHECK(findButton(v,@"자세히 보기"));
 [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]];
 CHECK(!findButton(v,@"자세히 보기"));
 auto runFor=[](double seconds){
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
 };
 check(8,3);check(9,0);check(6,0);check(7,0);
 CHECK(!AudioUnitSetParameter(u,3,0,0,0,0));
 CHECK(!AudioUnitSetParameter(u,2,0,0,0,0));
 runFor(.35);
 for(int character=0;character<4;++character){
   CHECK(!AudioUnitSetParameter(u,15,0,0,0,0)); runFor(.1);
   click(@"캐릭터 선택");
   if(!character) capture(@"characters");
   NSButton* preview=findTag(v,500+character); CHECK(preview); [preview performClick:nil];
   check(15,1<<character);
   click(@"닫기"); runFor(.15);
   capture([NSString stringWithFormat:@"character%d",character]);
 }
 CHECK(!AudioUnitSetParameter(u,15,0,0,0,0)); runFor(.1);
 click(@"캐릭터 선택"); NSButton* cool=findTag(v,501); CHECK(cool); [cool performClick:nil];
 check(15,2);
 for(int i:{0,2,3}) {
    [findTag(v,500+i) performClick:nil];
    if(i!=3) {
        click(@"닫기");runFor(.15);capture(i==0?@"duo":@"trio");click(@"캐릭터 선택");
    }
 }
 check(15,15);capture(@"four-on");click(@"닫기");runFor(.25);capture(@"ensemble");
 auto selectVoice=[&](int i){
    auto button=findTag(v,800+i); CHECK(button && !button.hidden);
    auto center=[button convertPoint:NSMakePoint(NSMidX(button.bounds),NSMidY(button.bounds)) toView:v.superview];
    CHECK([v hitTest:center]==button);
    [button performClick:nil];check(8,i);
 };
 selectVoice(0);click(@"꼭 안기");check(0,1);
 selectVoice(2);check(0,0);click(@"상냥하게 쓰다듬기");check(6,.25f);
 selectVoice(3);check(6,0);click(@"머리핀 꽂아주기");check(7,1);
 selectVoice(1);check(7,0);click(@"칭찬하기");check(2,.25f);
 selectVoice(0);check(0,1);check(6,0);check(7,0);check(2,0);
 selectVoice(2);check(6,.25f);check(0,0);check(7,0);
 click(@"더욱 쓰다듬기");runFor(.08);capture(@"individual");
 selectVoice(3);check(7,1);check(6,0);check(2,0);
 NSLog(@"인물별 포옹·쓰다듬기·칭찬·머리핀 독립 조작 확인");
 click(@"→");runFor(.32);click(@"→");runFor(.32);
 float moved=0;CHECK(!AudioUnitGetParameter(u,4,0,0,&moved));CHECK(moved>.9f);
 capture(@"exchange");
 [findTag(v,801) performClick:nil];check(8,1);
 click(@"캐릭터 선택");
 for(int i:{0,2,3}) [findTag(v,500+i) performClick:nil];
 check(15,2);click(@"닫기");
 CHECK(!AudioUnitSetParameter(u,4,0,0,.5,0));runFor(.15);
 click(@"설정"); click(@"세부 설정");
 NSButton* dial=findTag(v,700);CHECK(dial);
 auto turn=[&](NSEventType type,int y,int clicks=1) {
    auto e=[NSEvent mouseEventWithType:type location:NSMakePoint(100,y) modifierFlags:0 timestamp:0
        windowNumber:w.windowNumber context:nil eventNumber:1 clickCount:clicks pressure:1];
    if(type==NSEventTypeLeftMouseDown) [dial mouseDown:e];
    else if(type==NSEventTypeLeftMouseUp) [dial mouseUp:e];
    else [dial mouseDragged:e];
 };
 turn(NSEventTypeLeftMouseDown,100);turn(NSEventTypeLeftMouseDragged,106);turn(NSEventTypeLeftMouseUp,106);check(10,6750);
 turn(NSEventTypeLeftMouseDown,106,2);turn(NSEventTypeLeftMouseUp,106);check(10,6500);
 deltaEvent.scrollingDeltaY=16;deltaEvent.phase=NSEventPhaseBegan;[dial scrollWheel:(NSEvent*)deltaEvent];check(10,6750);
 for(int i=1;i<5;++i) {
    NSButton* knob=findTag(v,700+i);CHECK(knob);
    [knob keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
         windowNumber:w.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:i==3?125:126]];
 }
 check(11,1);check(12,1);check(13,.95f);check(14,45);capture(@"manual");
 click(@"닫기");
 click(@"상냥하게 쓰다듬기");check(6,.25);
 for(int i=2;i<=4;i++){click(@"더욱 쓰다듬기");check(6,i*.25);}
 capture(@"stroke");click(@"자세히 보기");capture(@"stroke-detail");click(@"닫기");
 click(@"손 거두기");check(6,0);
 click(@"머리핀 꽂아주기");check(7,1);capture(@"pin");
 click(@"자세히 보기");capture(@"pin-detail");click(@"닫기");
 click(@"머리핀 빼기");check(7,0);
 click(@"설정");click(@"日本語");check(9,1);capture(@"settings-ja");click(@"詳細設定");capture(@"manual-ja");click(@"閉じる");
 click(@"ヘアピンをつける");check(7,1);capture(@"japanese");
 click(@"設定");click(@"English");check(9,2);capture(@"settings-en");click(@"Manual");capture(@"manual-en");click(@"Close");
 click(@"Remove the hairpin");check(7,0);capture(@"english");
 click(@"Settings");click(@"한국어");check(9,0);click(@"닫기");
 auto panValue=[&](){float p;CHECK(!AudioUnitGetParameter(u,4,0,0,&p));return p;};
 CHECK(!AudioUnitSetParameter(u,4,0,0,.5f,0));
 runFor(.3);
 int directions[]={1,-1};
 for(int dir:directions){
    NSButton *arrow=findButton(v,dir>0?@"→":@"←"); CHECK(arrow);
    NSPoint point=[arrow convertPoint:NSMakePoint(NSMidX(arrow.bounds),NSMidY(arrow.bounds)) toView:nil];
    auto event=[&](NSEventType type){return [NSEvent mouseEventWithType:type location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];};
    float start=panValue(),prev=start,step=0;int changes=0;
    [arrow mouseDown:event(NSEventTypeLeftMouseDown)];
    for(int n=0;n<18;n++){
        runFor(.019);
        float current=panValue(),delta=(current-prev)*dir;
        CHECK(delta>=-0.0001f);
        changes+=delta>.0001;step=fmax(step,delta);prev=current;
    }
    [arrow mouseUp:event(NSEventTypeLeftMouseUp)];
    runFor(.46);
    NSLog(@"이동 %d, %.3f → %.3f, 갱신 %d회, 최대 간격 %.4f",dir,start,panValue(),changes,step);
    CHECK(changes>=9 && step<.05 && (panValue()-start)*dir>.04);
    float stopped=panValue(); runFor(.12);CHECK(fabs(stopped-panValue())<.0001);
 }
 float original=panValue();
 click(@"→");runFor(.46);check(4,original+.05f);
 click(@"←");runFor(.46);check(4,original);
 // Exercise every nonempty membership and each image toggle through the actual panel.
 for (int mask=1;mask<16;++mask) {
    CHECK(!AudioUnitSetParameter(u,15,0,0,mask,0)); runFor(.08);
    click(@"캐릭터 선택");
    if(mask==5) capture(@"mixed");
    for(int i=0;i<4;++i) {
       NSButton* choice=findTag(v,500+i); CHECK(choice && choice.enabled);
       [choice performClick:nil]; check(15,mask^(1<<i));
       choice=findTag(v,500+i); CHECK(choice); [choice performClick:nil]; check(15,mask);
    }
    click(@"닫기"); runFor(.08);
 }
 CHECK(!AudioUnitSetParameter(u,15,0,0,5,0)); runFor(.12);
 selectVoice(0); click(@"설정"); click(@"세부 설정");
 capture(@"manual-multi");
 NSButton* multiDial=findTag(v,700); CHECK(multiDial);
 float otherBefore=0; CHECK(!AudioUnitGetParameter(u,16+2*10+5,0,0,&otherBefore));
 [multiDial keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
      windowNumber:w.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:126]];
 float edited=0; CHECK(!AudioUnitGetParameter(u,16+5,0,0,&edited));
 CHECK(fabs(edited-6750)<.001); check(16+2*10+5,otherBefore);
 click(@"닫기");
 NSLog(@"활성 조합 15개, 이미지 토글과 다중 캐릭터 세부 설정 확인");
 w.contentView=nil;
 NSLog(@"640×480 시계·인물·세 언어·동작 화면 검사 통과, 컨트롤 기본 서체 %@",face);
} }
