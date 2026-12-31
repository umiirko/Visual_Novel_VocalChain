#import "Art.h"
#import "Game.hpp"
#import "Icons.h"
#import "PixelFont.h"
#import <AudioToolbox/AUCocoaUIView.h>
#import <AudioToolbox/AudioUnitUtilities.h>
#include <algorithm>
#include <array>
#include <cmath>

namespace {
constexpr CGFloat width = 640;
constexpr CGFloat height = 480;
constexpr CGFloat sceneHeight = 300;
constexpr unsigned ink = 0x101836;
constexpr unsigned nightBlue = 0x182344;
constexpr unsigned rowBlue = 0x2A3D72;
constexpr unsigned rim = 0xE9EDFF;
constexpr unsigned innerRim = 0x9CAEDC;
constexpr unsigned muted = 0xCDD8FA;
constexpr unsigned amber = 0xFFD38A;
constexpr unsigned dark = 0x090E23;
const NSRect dialogueFrame = NSMakeRect(13, 302, 614, 166);
const NSRect overlayFrame = NSMakeRect(68, 39, 504, 402);
constexpr AudioUnitParameterID messageSeconds = waifu::Seconds;
constexpr float panStep = 0.05f;
constexpr float panRate = 0.45f;
constexpr float panSpeed = 0.78f * panRate;
constexpr float panAcceleration = 5.5f * panRate * panRate;
constexpr NSInteger hugBase = 100;
constexpr NSInteger placeBase = 200;
constexpr NSInteger secondsBase = 300;
constexpr NSInteger characterBase = 500;
constexpr NSInteger languageBase = 600;
enum Command : NSInteger {
    praise = 1, calm, clockControl, left, right, places, settings, details, closePanel,
    characters, stroke, withdraw, pin
};

NSString* local(int language, NSString* korean, NSString* japanese, NSString* english) {
    return language == 1 ? japanese : language == 2 ? english : korean;
}

NSString* clockTitle(int hour) {
    return [NSString stringWithFormat:@"%02d:00", hour];
}

NSColor* color(unsigned rgb) {
    return [NSColor colorWithSRGBRed:((rgb >> 16) & 255) / 255.0
                               green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

void fill(NSRect box, unsigned rgb) {
    [color(rgb) setFill];
    NSRectFill(box);
}

void strokeFrame(NSRect box, unsigned rgb) {
    [color(rgb) setFill];
    NSFrameRectWithWidth(box, 1);
}

void wash(NSRect box, unsigned rgb, CGFloat opacity) {
    [[color(rgb) colorWithAlphaComponent:opacity] setFill];
    NSRectFillUsingOperation(box, NSCompositingOperationSourceOver);
}

void frame(NSRect box) {
    strokeFrame(box, rim);
    strokeFrame(NSInsetRect(box, 4, 4), innerRim);
    for (CGFloat x : {NSMinX(box), NSMaxX(box) - 6}) {
        for (CGFloat y : {NSMinY(box), NSMaxY(box) - 6}) {
            fill(NSMakeRect(x, y, 6, 2), rim);
            fill(NSMakeRect(x < NSMidX(box) ? x : x + 4, y, 2, 6), rim);
        }
    }
}

void marker(CGFloat x, CGFloat y, unsigned rgb) {
    for (int i = 0; i < 5; ++i)
        fill(NSMakeRect(x, y + i * 2, (3 - std::abs(i - 2)) * 2, 2), rgb);
}

NSFont* storyFont(CGFloat size = 14, int language = 0) {
    NSArray<NSString*>* faces = language == 1
        ? @[@"GulimChe", @"Gulim", @"HiraMaruProN-W4", @"HiraginoSans-W4", @"AppleGothic"]
        : @[@"GulimChe", @"Gulim", @"AppleGothic", @"AppleSDGothicNeo-Medium"];
    for (NSString* face in faces)
        if (NSFont* font = [NSFont fontWithName:face size:size]) return font;
    return [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
}

void drawPixels(NSImage* image, NSRect rect) {
    if (!image) return;
    [image drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
             fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation:@(NSImageInterpolationNone)}];
}

double nextBlink(double now) {
    return now + 2.8 + arc4random_uniform(3100) / 1000.0;
}

NSString* string(const std::string& value) {
    return [NSString stringWithUTF8String:value.c_str()];
}


}

@interface WADotLabel : NSTextField
@property(nonatomic) int dotLanguage;
@end

@implementation WADotLabel
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    NSRect area = NSInsetRect(self.bounds, 2, 0);
    WAPixelFontDraw(self.stringValue, area, self.textColor ?: color(rim), self.dotLanguage,
                    self.maximumNumberOfLines > 1);
}
@end

namespace {
NSTextField* label(NSView* container, NSString* title, NSRect rect, CGFloat size, unsigned rgb) {
    NSTextField* view = [[WADotLabel alloc] initWithFrame:rect];
    view.stringValue = title;
    view.editable = view.selectable = view.bezeled = view.drawsBackground = NO;
    view.frame = rect;
    view.font = storyFont(size);
    view.textColor = color(rgb);
    [container addSubview:view];
    return view;
}

AudioUnitParameter parameter(AudioUnit unit, AudioUnitParameterID id) {
    return {unit, id, kAudioUnitScope_Global, 0};
}

void gesture(AudioUnit unit, AudioUnitParameterID id, AudioUnitEventType type) {
    AudioUnitEvent event = {};
    event.mEventType = type;
    event.mArgument.mParameter = parameter(unit, id);
    AUEventListenerNotify(nullptr, nullptr, &event);
}

bool readState(AudioUnit unit, waifu::State& state) {
    for (AudioUnitParameterID id = 0; id < waifu::Count; ++id) {
        if (AudioUnitGetParameter(unit, id, kAudioUnitScope_Global, 0, &state.value[id]) != noErr)
            return false;
    }
    return true;
}

float readSeconds(AudioUnit unit, float fallback) {
    AudioUnitParameterValue value = fallback;
    if (AudioUnitGetParameter(unit, messageSeconds, kAudioUnitScope_Global, 0, &value) != noErr
        || !std::isfinite(value))
        return fallback;
    return std::clamp(value, 1.f, 10.f);
}
}

@interface WAChoice : NSButton
@property(nonatomic) int dotLanguage;
@property(nonatomic) BOOL chosen;
@property(nonatomic) BOOL framed;
@property(nonatomic) BOOL showsMarker;
@property(nonatomic) BOOL hovered;
@property(nonatomic, strong) NSImage* pixelImage;
@property(nonatomic, copy) NSString* visibleTitle;
@property(nonatomic, copy) void (^beginTracking)(void);
@property(nonatomic, copy) void (^endTracking)(BOOL);
@property(nonatomic, copy) BOOL (^handleKey)(NSEvent*);
@property(nonatomic, copy) BOOL (^handleKeyRelease)(NSEvent*);
@property(nonatomic, copy) void (^clockPointer)(NSEvent*);
@property(nonatomic, copy) void (^clockStep)(NSInteger);
@property(nonatomic, copy) void (^handleScroll)(NSEvent*);
@property(nonatomic) BOOL displaysClock;
@property(nonatomic) CGFloat clockHour;
@end

namespace {
void clockFace(int cx, int cy, CGFloat hour, unsigned accent) {
    for (int y = -11; y <= 11; ++y) {
        const int x = std::lround(std::sqrt(121.0 - y * y));
        fill(NSMakeRect(cx - x, cy + y, 2, 1), innerRim);
        fill(NSMakeRect(cx + x - 1, cy + y, 2, 1), innerRim);
    }
    for (int mark = 0; mark < 12; ++mark) {
        const double angle = mark * M_PI / 6;
        fill(NSMakeRect(cx + std::round(8 * std::sin(angle)), cy - std::round(8 * std::cos(angle)),
                        mark % 3 == 0 ? 2 : 1, 1), rim);
    }
    fill(NSMakeRect(cx, cy - 7, 1, 8), muted);
    const double angle = hour * M_PI / 6;
    for (int step = 1; step <= 14; ++step) {
        const double radius = step * 0.5;
        fill(NSMakeRect(cx + std::round(radius * std::sin(angle)),
                        cy - std::round(radius * std::cos(angle)), 2, 2), accent);
    }
    fill(NSMakeRect(cx - 1, cy - 1, 3, 3), accent);
}
}

@implementation WAChoice
- (BOOL)isFlipped { return YES; }
- (void)setChosen:(BOOL)chosen {
    if (_chosen == chosen) return;
    _chosen = chosen;
    [self setAccessibilitySelected:chosen];
    self.needsDisplay = YES;
}
- (BOOL)becomeFirstResponder {
    BOOL accepted = [super becomeFirstResponder];
    self.needsDisplay = YES;
    return accepted;
}
- (BOOL)resignFirstResponder {
    BOOL accepted = [super resignFirstResponder];
    self.needsDisplay = YES;
    return accepted;
}
- (void)mouseDown:(NSEvent*)event {
    if (!self.enabled) return;
    if (self.clockPointer) {
        [self.window makeFirstResponder:self];
        self.clockPointer(event);
    } else if (self.beginTracking) {
        [self.window makeFirstResponder:self];
        self.highlighted = YES;
        self.beginTracking();
    } else {
        [super mouseDown:event];
    }
}
- (BOOL)accessibilityPerformIncrement {
    if (!self.clockStep || !self.enabled) return NO;
    self.clockStep(1);
    return YES;
}
- (BOOL)accessibilityPerformDecrement {
    if (!self.clockStep || !self.enabled) return NO;
    self.clockStep(-1);
    return YES;
}
- (void)mouseDragged:(NSEvent*)event {
    if (self.clockPointer) self.clockPointer(event);
    else [super mouseDragged:event];
}
- (void)mouseUp:(NSEvent*)event {
    if (self.clockPointer) { self.clockPointer(event); return; }
    if (!self.endTracking) {
        [super mouseUp:event];
        return;
    }
    self.highlighted = NO;
    self.endTracking(NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds));
}
- (void)keyDown:(NSEvent*)event {
    if (self.handleKey && self.handleKey(event)) return;
    [super keyDown:event];
}
- (void)keyUp:(NSEvent*)event {
    if (self.handleKeyRelease && self.handleKeyRelease(event)) return;
    [super keyUp:event];
}
- (void)scrollWheel:(NSEvent*)event {
    if (self.enabled && self.handleScroll) self.handleScroll(event);
    else [super scrollWheel:event];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea* area in self.trackingAreas)
        if (area.owner == self) [self removeTrackingArea:area];
    NSTrackingArea* hover = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:hover];
}
- (void)mouseEntered:(NSEvent*)event {
    self.hovered = YES;
    self.needsDisplay = YES;
}
- (void)mouseExited:(NSEvent*)event {
    self.hovered = NO;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirtyRect {
    NSRect box = self.bounds;
    BOOL focused = self.window.firstResponder == self && self.window.keyWindow;
    BOOL active = self.enabled && (self.hovered || focused || self.highlighted);
    if (self.framed) {
        fill(box, self.highlighted ? 0x425383 : active ? rowBlue : ink);
        frame(box);
        if (self.chosen) fill(NSMakeRect(7, floor(NSMidY(box) - 2), 4, 4), amber);
    } else if (active || self.chosen) {
        fill(NSInsetRect(box, 1, 0), self.highlighted ? 0x43537E : rowBlue);
    }
    if (focused) strokeFrame(NSInsetRect(box, self.framed ? 6 : 1, self.framed ? 6 : 1), amber);
    unsigned textColor = !self.enabled ? innerRim : self.chosen || active ? amber : rim;
    if (self.tag == characters) textColor = amber;
    if (self.tag == left || self.tag == right) {
        const int direction = self.tag == left ? -1 : 1;
        const int cx = std::lround(NSMidX(box)), cy = std::lround(NSMidY(box));
        fill(NSMakeRect(cx - 9, cy - 1, 18, 3), textColor);
        for (int i = 0; i < 4; ++i) {
            const int x = cx + direction * (8 - 2 * i) - 1;
            fill(NSMakeRect(x, cy - 1 - 2 * i, 3, 3), textColor);
            fill(NSMakeRect(x, cy - 1 + 2 * i, 3, 3), textColor);
        }
        return;
    }
    if (self.showsMarker && (self.chosen || active)) marker(11, floor(NSMidY(box) - 5), amber);
    NSImage* image = self.pixelImage;
    NSString* title = self.visibleTitle ?: self.title;
    if (self.displaysClock) clockFace(20, std::lround(NSMidY(box)), self.clockHour, textColor);
    if (image) {
        const NSSize size = image.size;
        const CGFloat x = self.showsMarker ? 26 : floor((box.size.width - size.width) * 0.5);
        const CGFloat y = floor((box.size.height - size.height) * 0.5);
        drawPixels(image, NSMakeRect(x, y, size.width, size.height));
    }
    const CGFloat contentLeft = self.displaysClock ? 37 : self.showsMarker ? (image ? 26 + image.size.width + 14 : 26) : 0;
    const CGFloat availableWidth = box.size.width - contentLeft - (self.framed || self.showsMarker ? 7 : 0);
    NSSize size = WAPixelFontMeasure(title, self.dotLanguage);
    const CGFloat x = contentLeft > 0 ? contentLeft : std::max(2.0, floor((box.size.width - size.width) * 0.5));
    const CGFloat glyphHeight = std::min(box.size.height, size.height);
    const CGFloat y = floor((box.size.height - glyphHeight) * 0.5);
    WAPixelFontDraw(title, NSMakeRect(x, y, availableWidth, glyphHeight), color(textColor), self.dotLanguage, NO);
}
@end

@interface WAPlate : NSView
@end

@implementation WAPlate
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    wash(self.bounds, dark, 0.71);
    wash(NSOffsetRect(overlayFrame, 6, 7), dark, 0.55);
    wash(overlayFrame, ink, 0.97);
    frame(overlayFrame);
    fill(NSMakeRect(91, 91, 458, 1), innerRim);
}
@end

@interface WAGameView : NSView
- (instancetype)initWithUnit:(AudioUnit)unit;
@end

@implementation WAGameView {
    AudioUnit _unit;
    waifu::State _state;
    waifu::Event _event;
    float _seconds;
    float _visualPan;
    float _motion;
    float _idle;
    float _panVelocity;
    float _panOrigin;
    float _panReleaseStart;
    float _panReleaseTarget;
    float _panReleaseVelocity;
    CFTimeInterval _panReleaseTime;
    CFTimeInterval _panReleaseDuration;
    CFTimeInterval _lastTick;
    NSInteger _panDirection;
    NSInteger _panKey;
    NSInteger _panelKind;
    int _language;
    CGFloat _clockAngle;
    CGFloat _clockScroll, _clockAnchor;
    BOOL _clockHeld, _clockGesture;
    CFTimeInterval _nextBlink;
    CFTimeInterval _petUntil;
    CFTimeInterval _messageEnd;
    BOOL _blinking;
    BOOL _panTracking;
    NSImage* _scene;
    NSTimer* _clock;
    WAChoice* _timeControl;
    WAChoice* _location;
    WAChoice* _character;
    WAChoice* _preferences;
    WAChoice* _left;
    WAChoice* _right;
    NSTextField* _dialogue;
    NSTextField* _notice;
    WAChoice* _detail;
    WAChoice* _previousFocus;
    WAPlate* _overlay;
    NSMutableArray<WAChoice*>* _choices;
    NSMutableArray<WAChoice*>* _overlayChoices;
    waifu::Action _lastAction;
}

- (instancetype)initWithUnit:(AudioUnit)unit {
    self = [super initWithFrame:NSMakeRect(0, 0, width, height)];
    if (!self) return nil;
    _unit = unit;
    readState(_unit, _state);
    _language = int(_state.value[waifu::Language]);
    _clockAngle = waifu::hourFor(_state.value[waifu::Time]);
    _lastAction = waifu::Action::Character;
    _visualPan = _state.value[waifu::Pan];
    _seconds = readSeconds(_unit, 2);
    _nextBlink = nextBlink(NSProcessInfo.processInfo.systemUptime);
    _panKey = -1;
    _choices = [NSMutableArray array];

    _timeControl = [self addChoice:@"" command:clockControl rect:NSMakeRect(14, 12, 98, 34) to:self];
    _timeControl.displaysClock = YES;
    _timeControl.clockHour = _clockAngle;
    __weak WAGameView* weakSelf = self;
    _timeControl.clockPointer = ^(NSEvent* event) { [weakSelf pointerTime:event]; };
    _timeControl.clockStep = ^(NSInteger delta) { [weakSelf stepTime:delta]; };
    _timeControl.handleScroll = ^(NSEvent* event) { [weakSelf scrollTime:event]; };
    _location = [self addChoice:@"" command:places rect:NSMakeRect(120, 12, 137, 34) to:self];
    _character = [self addChoice:@"" command:characters rect:NSMakeRect(27, 288, 162, 32) to:self];
    _timeControl.framed = _location.framed = _character.framed = YES;

    _left = [self addChoice:@"←" command:left rect:NSMakeRect(14, 253, 38, 30) to:self];
    _right = [self addChoice:@"→" command:right rect:NSMakeRect(588, 253, 38, 30) to:self];
    for (WAChoice* arrow in @[_left, _right]) {
        NSInteger direction = arrow == _left ? -1 : 1;
        arrow.framed = YES;
        arrow.font = storyFont(16, _language);
        arrow.beginTracking = ^{ [weakSelf startPan:direction key:-1]; };
        arrow.endTracking = ^(BOOL acceptTap) { [weakSelf releasePan:direction key:-1 acceptTap:acceptTap]; };
    }
    _preferences = [self addChoice:@"" command:settings rect:NSMakeRect(500, 12, 90, 34) to:self];
    _preferences.framed = YES;

    _dialogue = label(self, @"", NSMakeRect(31, 329, 353, 59), 16, rim);
    _dialogue.lineBreakMode = NSLineBreakByWordWrapping;
    _dialogue.maximumNumberOfLines = 3;
    _notice = label(self, @"", NSMakeRect(31, 401, 257, 61), 14, amber);
    _notice.lineBreakMode = NSLineBreakByWordWrapping;
    _notice.maximumNumberOfLines = 3;
    _notice.hidden = YES;
    _detail = [self addChoice:@"" command:details rect:NSMakeRect(294, 411, 89, 32) to:self];
    _detail.framed = YES;
    _detail.hidden = YES;

    CGFloat rowY = 309;
    for (NSInteger command : {hugBase + 1, hugBase + 2, hugBase, NSInteger(praise),
                              NSInteger(calm), NSInteger(stroke), NSInteger(withdraw), NSInteger(pin)}) {
        WAChoice* reply = [self addChoice:@"" command:command rect:NSMakeRect(405, rowY, 210, 19) to:self];
        reply.showsMarker = YES;
        rowY += 19;
    }

    [self wireKeys:_choices];
    [self reflectState];
    [self updateDialogue:_lastAction];
    [self rebuildScene];
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }

- (void)viewWillMoveToWindow:(NSWindow*)window {
    [self endClock];
    if (self.window) {
        [NSNotificationCenter.defaultCenter removeObserver:self name:NSWindowDidResignKeyNotification object:self.window];
        [self cancelPan];
    }
    [super viewWillMoveToWindow:window];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [_clock invalidate];
    _clock = nil;
    if (!self.window) return;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(windowResignedKey:)
                                              name:NSWindowDidResignKeyNotification object:self.window];
    __weak WAGameView* weakSelf = self;
    _lastTick = NSProcessInfo.processInfo.systemUptime;
    _clock = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer* timer) {
        WAGameView* view = weakSelf;
        if (view) [view tick];
        else [timer invalidate];
    }];
    [[NSRunLoop mainRunLoop] addTimer:_clock forMode:NSRunLoopCommonModes];
    [[NSRunLoop mainRunLoop] addTimer:_clock forMode:NSEventTrackingRunLoopMode];
    [self tick];
}

- (void)dealloc {
    [self endClock];
    [_clock invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_panTracking) gesture(_unit, waifu::Pan, kAudioUnitEvent_EndParameterChangeGesture);
}

- (WAChoice*)addChoice:(NSString*)title command:(NSInteger)command rect:(NSRect)rect to:(NSView*)container {
    WAChoice* choice = [[WAChoice alloc] initWithFrame:rect];
    choice.title = title;
    choice.tag = command;
    choice.dotLanguage = _language;
    choice.target = self;
    choice.action = @selector(choose:);
    choice.bordered = NO;
    choice.font = storyFont(14, _language);
    choice.focusRingType = NSFocusRingTypeNone;
    __weak WAGameView* weakSelf = self;
    choice.handleKey = ^BOOL(NSEvent* key) { return [weakSelf handleGameKey:key]; };
    choice.handleKeyRelease = ^BOOL(NSEvent* key) { return [weakSelf handleGameKeyRelease:key]; };
    [choice setButtonType:NSButtonTypeMomentaryChange];
    [container addSubview:choice];
    [(container == self ? _choices : _overlayChoices) addObject:choice];
    return choice;
}

- (void)wireKeys:(NSArray<WAChoice*>*)choices {
    for (NSUInteger i = 0; i < choices.count; ++i) {
        NSUInteger next = (i + 1) % choices.count;
        choices[i].nextKeyView = choices[next];
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect sceneRect = NSMakeRect(0, 0, width, sceneHeight);
    if (NSIntersectsRect(dirtyRect, sceneRect)) {
        fill(sceneRect, nightBlue);
        drawPixels(_scene, sceneRect);
    }
    if (!NSIntersectsRect(dirtyRect, NSMakeRect(0, 288, width, height - 288))) return;

    fill(NSMakeRect(0, sceneHeight, width, height - sceneHeight), dark);
    fill(dialogueFrame, nightBlue);
    fill(NSMakeRect(401, 307, 221, 156), ink);
    frame(dialogueFrame);
    fill(NSMakeRect(397, 307, 1, 156), innerRim);
    fill(NSMakeRect(31, 394, 352, 1), 0x6379A8);
}

- (void)rebuildScene {
    _scene = WAScene(int(_state.value[waifu::Place]), _state.value[waifu::Time],
                     _state.value[waifu::Warmth], _state.value[waifu::Hug], _visualPan, _motion, _idle, _blinking,
                     int(_state.value[waifu::Character]), _state.value[waifu::Pin] >= 0.5f);
    [self setNeedsDisplayInRect:NSMakeRect(0, 0, width, sceneHeight)];
}

- (NSString*)titleFor:(NSInteger)command {
    const int lang = _language;
    switch (command) {
        case clockControl: return local(lang, @"시간 변경", @"時刻を変更", @"Change time");
        case places: return local(lang, @"장소 이동", @"場所を移動", @"Change location");
        case characters: return local(lang, @"캐릭터 선택", @"キャラクター選択", @"Choose character");
        case settings: return local(lang, @"설정", @"設定", @"Settings");
        case details: return local(lang, @"자세히 보기", @"詳しく見る", @"View details");
        case closePanel: return local(lang, @"닫기", @"閉じる", @"Close");
        case hugBase: return local(lang, @"풀기", @"離す", @"Let go");
        case hugBase + 1: return local(lang, @"가볍게 안기", @"そっと抱きしめる", @"Hug gently");
        case hugBase + 2: return local(lang, @"꼭 안기", @"ぎゅっと抱きしめる", @"Hug tightly");
        case praise: return local(lang, @"칭찬하기", @"ほめる", @"Give a compliment");
        case calm: return local(lang, @"진정시키기", @"落ち着かせる", @"Help her relax");
        case stroke:
            return _state.value[waifu::Stroke] > 0
                ? local(lang, @"더욱 쓰다듬기", @"もっとなでる", @"Pet her a little more")
                : local(lang, @"상냥하게 쓰다듬기", @"やさしくなでる", @"Pet her gently");
        case withdraw: return local(lang, @"손 거두기", @"手を引く", @"Draw your hand back");
        case pin:
            return _state.value[waifu::Pin] >= 0.5f
                ? local(lang, @"머리핀 빼기", @"ヘアピンを外す", @"Remove the hairpin")
                : local(lang, @"머리핀 꽂아주기", @"ヘアピンをつける", @"Put a hairpin on her");
        case left: return @"←";
        case right: return @"→";
    }
    return @"";
}

- (void)reflectState {
    const int language = int(_state.value[waifu::Language]);
    const BOOL languageChanged = _language != language;
    _language = language;
    if (languageChanged) {
        [self clearNotice];
        const NSInteger panel = _panelKind;
        NSResponder* focused = self.window.firstResponder;
        const NSInteger focusedTag = [focused isKindOfClass:WAChoice.class] ? ((WAChoice*)focused).tag : 0;
        [self hidePanel];
        if (panel && panel != details) {
            [self showPanel:panel];
            for (WAChoice* choice in _overlayChoices) {
                if (choice.tag == focusedTag) {
                    [self.window makeFirstResponder:choice];
                    break;
                }
            }
        }
        [self updateDialogue:_lastAction];
    }
    const int hour = waifu::hourFor(_state.value[waifu::Time]);
    const int place = int(_state.value[waifu::Place]);
    const int character = int(_state.value[waifu::Character]);
    const float hugging = _state.value[waifu::Hug];
    NSString* where = [NSString stringWithUTF8String:waifu::placeName(place, language)];
    NSString* who = [NSString stringWithUTF8String:waifu::characterName(character, language)];
    for (WADotLabel* text in @[_dialogue, _notice]) {
        text.font = storyFont(text.font.pointSize, language);
        text.dotLanguage = language;
        text.needsDisplay = YES;
    }
    for (WAChoice* choice in _choices) {
        choice.dotLanguage = language;
        NSString* title = [self titleFor:choice.tag];
        if (![choice.title isEqualToString:title]) choice.title = title;
        choice.font = storyFont(choice.tag == left || choice.tag == right || choice.tag == characters ? 16 : 14, language);
        if (choice.tag == hugBase) choice.chosen = hugging == 0;
        if (choice.tag == hugBase + 1) choice.chosen = hugging > 0 && hugging < 0.75f;
        if (choice.tag == hugBase + 2) choice.chosen = hugging >= 0.75f;
        if (choice.tag == stroke) choice.chosen = _state.value[waifu::Stroke] > 0;
        if (choice.tag == withdraw) choice.enabled = _state.value[waifu::Stroke] > 0;
        if (choice.tag == pin) choice.chosen = _state.value[waifu::Pin] >= 0.5f;
    }
    _timeControl.visibleTitle = clockTitle(hour);
    _timeControl.toolTip = local(language, @"스크롤하거나 누른 채 위아래로 끌어 한 시간씩 변경",
        @"スクロールまたは上下のドラッグで1時間ずつ変更", @"Scroll or drag vertically to change by one hour");
    [_timeControl setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@", _timeControl.title, _timeControl.visibleTitle]];
    [_timeControl setAccessibilityHelp:_timeControl.toolTip];
    _location.visibleTitle = [NSString stringWithFormat:@"%@ ▾", where];
    [_location setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@", _location.title, where]];
    _character.visibleTitle = [NSString stringWithFormat:@"%@  ▾", who];
    _character.toolTip = _character.title;
    [_character setAccessibilityLabel:[NSString stringWithFormat:@"%@, %@", _character.title, who]];
    [_left setAccessibilityLabel:local(language, @"왼쪽으로 이동", @"左に移動", @"Move left")];
    [_right setAccessibilityLabel:local(language, @"오른쪽으로 이동", @"右に移動", @"Move right")];
    [_timeControl setNeedsDisplay:YES];
    [_location setNeedsDisplay:YES];
    [_character setNeedsDisplay:YES];
    for (WAChoice* choice in _overlayChoices) {
        const NSInteger tag = choice.tag;
        if (tag >= languageBase) choice.chosen = tag - languageBase == language;
        else if (tag >= characterBase) choice.chosen = tag - characterBase == character;
        else if (tag >= secondsBase) choice.chosen = tag - secondsBase == std::lround(_seconds);
        else if (tag >= placeBase) choice.chosen = tag - placeBase == place;
    }
}

- (void)updateClock:(float)elapsed reduceMotion:(BOOL)reduced {
    const int hour = waifu::hourFor(_state.value[waifu::Time]);
    const CGFloat delta = std::remainder(hour - _clockAngle, 24.0);
    if (std::abs(delta) < 0.001) return;
    _clockAngle += reduced || std::abs(delta) < 0.06 ? delta : delta * (1.0f - std::exp(-elapsed * 16.0f));
    _clockAngle = std::fmod(_clockAngle + 24.0, 24.0);
    _timeControl.clockHour = _clockAngle;
    [_timeControl setNeedsDisplay:YES];
}

- (void)endClock {
    _clockHeld = NO;
    _clockScroll = 0;
    if (_clockGesture) gesture(_unit, waifu::Time, kAudioUnitEvent_EndParameterChangeGesture);
    _clockGesture = NO;
}

- (void)pointerTime:(NSEvent*)event {
    if (event.type == NSEventTypeLeftMouseUp) { [self endClock]; return; }
    if (_overlay) return;
    const CGFloat y = event.locationInWindow.y;
    if (event.type == NSEventTypeLeftMouseDown) {
        [self endClock];
        _clockAnchor = y;
        _clockHeld = YES;
        return;
    }
    if (!_clockHeld) return;
    const NSInteger steps = NSInteger((y - _clockAnchor) / 16);
    if (!steps) return;
    _clockAnchor += steps * 16;
    if (!_clockGesture) {
        _clockGesture = YES;
        gesture(_unit, waifu::Time, kAudioUnitEvent_BeginParameterChangeGesture);
    }
    [self stepTime:steps];
}

- (void)stepTime:(NSInteger)delta {
    if (_overlay || !(delta % 24)) return;
    AudioUnitParameterValue time = _state.value[waifu::Time];
    if (AudioUnitGetParameter(_unit, waifu::Time, kAudioUnitScope_Global, 0, &time) != noErr) return;
    const int hour = (waifu::hourFor(time) + int(delta) % 24 + 24) % 24;
    [self act:waifu::Action::Time value:float(hour) / 23.0f];
}

- (void)scrollTime:(NSEvent*)event {
    if (_overlay || _clockHeld || event.momentumPhase != NSEventPhaseNone) return;
    if (event.phase == NSEventPhaseCancelled) { _clockScroll = 0; return; }
    if (event.phase == NSEventPhaseBegan) _clockScroll = 0;
    if (event.phase == NSEventPhaseEnded && !event.scrollingDeltaY) { _clockScroll = 0; return; }
    const CGFloat movement = event.scrollingDeltaY;
    if (movement == 0) return;
    if (!event.hasPreciseScrollingDeltas) {
        [self stepTime:movement > 0 ? 1 : -1];
        return;
    }
    if (_clockScroll * movement < 0) _clockScroll = 0;
    _clockScroll += movement;
    constexpr CGFloat pixelsPerHour = 16.0;
    const NSInteger steps = static_cast<NSInteger>(_clockScroll / pixelsPerHour);
    if (steps) {
        _clockScroll -= steps * pixelsPerHour;
        [self stepTime:steps];
    }
}

- (void)tick {
    CFTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    const float elapsed = std::clamp(float(now - _lastTick), 0.0f, 0.05f);
    _lastTick = now;
    if (_messageEnd > 0 && now >= _messageEnd) [self clearNotice];
    waifu::State current = _state;
    bool sceneStateChanged = false;
    bool characterChanged = false;
    bool languageChanged = false;
    if (readState(_unit, current)) {
        for (auto id : {waifu::Hug, waifu::Time, waifu::Warmth, waifu::Place, waifu::Stroke, waifu::Pin, waifu::Character}) {
            if (_state.value[id] != current.value[id]) sceneStateChanged = true;
        }
        characterChanged = _state.value[waifu::Character] != current.value[waifu::Character];
        languageChanged = _state.value[waifu::Language] != current.value[waifu::Language];
        _state = current;
    }

    const float previousPan = _visualPan;
    const bool localPan = _panTracking;
    [self updatePan:now elapsed:elapsed];
    const BOOL reduceMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    [self updateClock:elapsed reduceMotion:reduceMotion];
    const float destination = _state.value[waifu::Pan];
    const float delta = destination - _visualPan;
    _visualPan = localPan || reduceMotion || std::abs(delta) < 0.0008f
        ? destination : _visualPan + delta * (1.0f - std::exp(-elapsed * 15.0f));
    const float motion = reduceMotion || elapsed <= 0 ? 0.0f :
        std::round(std::clamp((_visualPan - previousPan) / (elapsed * panSpeed), -1.0f, 1.0f) * 16.0f) / 16.0f;
    const float idle = reduceMotion ? 0.0f : float(std::round((0.5 - 0.5 * std::cos(now * 2.1)) * 16.0) / 16.0);
    const BOOL blink = !reduceMotion && ((now >= _nextBlink && now < _nextBlink + 0.11) || now < _petUntil);
    if (now >= _nextBlink + 0.11) _nextBlink = nextBlink(now);
    const bool sceneChanged = sceneStateChanged || previousPan != _visualPan || motion != _motion
        || idle != _idle || blink != _blinking;
    _motion = motion;
    _idle = idle;
    _blinking = blink;
    float seconds = readSeconds(_unit, _seconds);
    BOOL settingsChanged = seconds != _seconds;
    _seconds = seconds;
    if (sceneChanged) [self rebuildScene];
    if (sceneStateChanged || languageChanged || settingsChanged) [self reflectState];
    if (characterChanged) [self updateDialogue:waifu::Action::Character];
    [NSNotificationCenter.defaultCenter postNotificationName:@"WAPixelRefresh" object:self];
}

- (void)startPan:(NSInteger)direction key:(NSInteger)key {
    AudioUnitParameterValue current;
    if (AudioUnitGetParameter(_unit, waifu::Pan, kAudioUnitScope_Global, 0, &current) != noErr) {
        [self cancelPan];
        return;
    }
    _state.value[waifu::Pan] = current;
    const bool extendTap = _panReleaseDuration > 0 && _panDirection == direction;
    _panOrigin = extendTap ? _panReleaseTarget : current;
    if (_panDirection != direction) _panVelocity = 0.0f;
    _panReleaseDuration = 0;
    _panDirection = direction;
    _panKey = key;
    if (!_panTracking) {
        _panTracking = YES;
        gesture(_unit, waifu::Pan, kAudioUnitEvent_BeginParameterChangeGesture);
    }
}

- (void)cancelPan {
    if (_panTracking) gesture(_unit, waifu::Pan, kAudioUnitEvent_EndParameterChangeGesture);
    _panTracking = NO;
    _panDirection = 0;
    _panKey = -1;
    _panReleaseDuration = 0;
    _panVelocity = 0.0f;
    _left.highlighted = _right.highlighted = NO;
}

- (void)windowResignedKey:(NSNotification*)notification {
    [self endClock];
    [self cancelPan];
}

- (void)releasePan:(NSInteger)direction key:(NSInteger)key acceptTap:(BOOL)acceptTap {
    if (!_panTracking || _panReleaseDuration > 0 || _panDirection != direction || _panKey != key) return;
    AudioUnitParameterValue current;
    if (AudioUnitGetParameter(_unit, waifu::Pan, kAudioUnitScope_Global, 0, &current) != noErr) {
        [self cancelPan];
        return;
    }
    constexpr float coastDuration = 0.12f / panRate;
    const float coastDistance = _panVelocity * coastDuration * 0.5f;
    const float tapDistance = acceptTap ? direction * (_panOrigin - current) + panStep : 0.0f;
    const float distance = std::max(tapDistance, coastDistance);
    _panReleaseStart = current;
    _panReleaseTarget = std::clamp(current + direction * distance, 0.0f, 1.0f);
    const float travel = std::abs(_panReleaseTarget - current);
    if (travel < 0.00001f) {
        [self cancelPan];
        return;
    }
    const bool reduceMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    if (reduceMotion) {
        [self writePan:_panReleaseTarget];
        [self cancelPan];
        return;
    }
    _panReleaseTime = NSProcessInfo.processInfo.systemUptime;
    _panReleaseDuration = tapDistance > coastDistance ? 0.17 / panRate : coastDuration;
    _panReleaseVelocity = std::min(_panVelocity, float(3.0 * travel / _panReleaseDuration)) * direction;
}

- (void)writePan:(float)value {
    if (value == _state.value[waifu::Pan]) return;
    auto pan = parameter(_unit, waifu::Pan);
    if (AUParameterSet(nullptr, nullptr, &pan, value, 0) == noErr) {
        _state.value[waifu::Pan] = value;
    } else {
        [self cancelPan];
        [self showNotice:local(_language, @"이동을 반영할 수 없어요.",
            @"移動を反映できませんでした。", @"Could not update the position.") hasDetails:NO];
    }
}

- (void)updatePan:(CFTimeInterval)now elapsed:(float)elapsed {
    if (!_panTracking) return;
    if (_panReleaseDuration > 0) {
        const float phase = std::clamp(float((now - _panReleaseTime) / _panReleaseDuration), 0.0f, 1.0f);
        const float remaining = 1.0f - phase;
        const float blend = phase * phase * (3.0f - 2.0f * phase);
        // Cubic interpolation keeps the velocity at release and comes to rest at the target.
        const float tangent = phase * remaining * remaining * float(_panReleaseDuration) * _panReleaseVelocity;
        const float distance = _panReleaseTarget - _panReleaseStart;
        _panVelocity = std::abs(distance * 6.0f * phase * remaining / float(_panReleaseDuration)
                                + _panReleaseVelocity * remaining * (1.0f - 3.0f * phase));
        [self writePan:_panReleaseStart + distance * blend + tangent];
        if (phase >= 1.0f) [self cancelPan];
        return;
    }

    const float initialVelocity = _panVelocity;
    _panVelocity = std::min(panSpeed, _panVelocity + panAcceleration * elapsed);
    const float displacement = _panDirection * elapsed * (initialVelocity + _panVelocity) * 0.5f;
    const float position = std::clamp(_state.value[waifu::Pan] + displacement, 0.0f, 1.0f);
    [self writePan:position];
}

- (BOOL)handleGameKey:(NSEvent*)event {
    if (_overlay && event.keyCode == 53) {
        [self hidePanel];
        return YES;
    }
    NSEventModifierFlags modifiers = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl);
    if (!modifiers && !_overlay && self.window.firstResponder == _timeControl &&
        (event.keyCode == 125 || event.keyCode == 126)) {
        [self stepTime:event.keyCode == 126 ? 1 : -1];
        return YES;
    }
    if (!modifiers && !_overlay && (event.keyCode == 123 || event.keyCode == 124)) {
        if (!event.isARepeat) [self startPan:event.keyCode == 123 ? -1 : 1 key:event.keyCode];
        return YES;
    }
    return NO;
}

- (BOOL)handleGameKeyRelease:(NSEvent*)event {
    if (event.keyCode != 123 && event.keyCode != 124) return NO;
    [self releasePan:event.keyCode == 123 ? -1 : 1 key:event.keyCode acceptTap:YES];
    return YES;
}

- (void)keyDown:(NSEvent*)event {
    if (![self handleGameKey:event]) [super keyDown:event];
}

- (void)keyUp:(NSEvent*)event {
    if (![self handleGameKeyRelease:event]) [super keyUp:event];
}

- (BOOL)performKeyEquivalent:(NSEvent*)event {
    if (_overlay && event.keyCode == 53) {
        [self hidePanel];
        return YES;
    }
    return [super performKeyEquivalent:event];
}

- (void)tapPan:(NSInteger)direction {
    [self startPan:direction key:-1];
    [self releasePan:direction key:-1 acceptTap:YES];
}

- (void)choose:(WAChoice*)sender {
    const NSInteger command = sender.tag;
    if (command >= languageBase) {
        [self act:waifu::Action::Language value:float(command - languageBase)];
    } else if (command >= characterBase) {
        [self hidePanel];
        [self act:waifu::Action::Character value:float(command - characterBase)];
    } else if (command >= secondsBase) {
        [self changeSeconds:float(command - secondsBase)];
    } else if (command >= placeBase) {
        [self hidePanel];
        [self act:waifu::Action::Place value:float(command - placeBase)];
    } else if (command >= hugBase) {
        constexpr std::array<float, 3> strength{0, 0.45f, 1};
        [self act:waifu::Action::Hug value:strength[command - hugBase]];
    } else {
        switch (command) {
            case praise: [self act:waifu::Action::Praise value:0]; break;
            case calm: [self act:waifu::Action::Calm value:0]; break;
            case stroke: [self act:waifu::Action::Stroke value:0]; break;
            case withdraw: [self act:waifu::Action::Withdraw value:0]; break;
            case pin: [self act:waifu::Action::Pin value:0]; break;
            case left: [self tapPan:-1]; break;
            case right: [self tapPan:1]; break;
            case clockControl: [self.window makeFirstResponder:sender]; break;
            case places: case characters: case settings: case details: [self showPanel:command]; break;
            case closePanel: [self hidePanel]; break;
        }
    }
    [NSNotificationCenter.defaultCenter postNotificationName:@"WAPixelRefresh" object:self];
}

- (void)clearNotice {
    _messageEnd = 0;
    if (self.window.firstResponder == _detail) [self.window makeFirstResponder:self];
    _notice.hidden = YES;
    _detail.hidden = YES;
}

- (void)showNotice:(NSString*)notice hasDetails:(BOOL)hasDetails {
    _notice.stringValue = [notice stringByReplacingOccurrencesOfString:@"Pitch Correction" withString:@"Pitch\u00a0Correction"];
    _notice.hidden = NO;
    _detail.hidden = !hasDetails;
    _messageEnd = NSProcessInfo.processInfo.systemUptime + readSeconds(_unit, _seconds);
}

- (void)changeSeconds:(float)seconds {
    auto p = parameter(_unit, messageSeconds);
    gesture(_unit, messageSeconds, kAudioUnitEvent_BeginParameterChangeGesture);
    OSStatus status = AUParameterSet(nullptr, nullptr, &p, seconds, 0);
    gesture(_unit, messageSeconds, kAudioUnitEvent_EndParameterChangeGesture);
    if (status == noErr) {
        _seconds = readSeconds(_unit, _seconds);
        [self reflectState];
    } else {
        [self hidePanel];
        [self showNotice:local(_language, @"표시 시간을 변경할 수 없어요.",
            @"表示時間を変更できませんでした。", @"Could not change the display duration.") hasDetails:NO];
    }
}

- (void)act:(waifu::Action)action value:(float)value {
    waifu::Game game;
    if (!readState(_unit, game.state)) {
        [self showActionError:local(_language, @"현재 음향 설정을 읽을 수 없어요.",
            @"現在の音響設定を読み込めませんでした。", @"Could not read the current sound settings.")];
        return;
    }
    auto event = waifu::apply(game, action, value);
    if (!event.valid) return;
    auto p = parameter(_unit, event.param);
    const bool single = !_clockGesture || event.param != waifu::Time;
    if (single) gesture(_unit, event.param, kAudioUnitEvent_BeginParameterChangeGesture);
    OSStatus status = AUParameterSet(nullptr, nullptr, &p, event.after.value[event.param], 0);
    if (single) gesture(_unit, event.param, kAudioUnitEvent_EndParameterChangeGesture);
    if (status != noErr || !readState(_unit, event.after)) {
        [self showActionError:local(_language, @"음향 변화를 확인할 수 없어요.",
            @"音の変化を確認できませんでした。", @"Could not confirm the sound change.")];
        return;
    }
    if (action == waifu::Action::Stroke && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        _petUntil = NSProcessInfo.processInfo.systemUptime + 0.42;
        _blinking = YES;
    } else if (action != waifu::Action::Language) {
        _petUntil = 0;
        _blinking = NO;
    }
    _state = event.after;
    [self reflectState];
    if (event.param == waifu::Language || event.param == waifu::Pan) return;
    [self rebuildScene];
    if (event.before.value[event.param] == event.after.value[event.param]) return;
    _event = event;
    [self updateDialogue:action];
    if (!event.message.empty()) [self showNotice:string(event.message) hasDetails:!waifu::detailRows(event).empty()];
}

- (void)showActionError:(NSString*)message {
    if (_overlay) [self hidePanel];
    [self showNotice:message hasDetails:NO];
}

- (void)updateDialogue:(waifu::Action)action {
    const auto line = waifu::dialogue(_state, action);
    if (line.empty()) return;
    _lastAction = action;
    _dialogue.stringValue = string(line);
}

- (void)showPanel:(NSInteger)kind {
    [self endClock];
    if (_overlay || (kind == details && _detail.hidden)) return;
    [self cancelPan];
    _panelKind = kind;
    _overlay = [[WAPlate alloc] initWithFrame:self.bounds];
    _overlayChoices = [NSMutableArray array];
    if ([self.window.firstResponder isKindOfClass:WAChoice.class])
        _previousFocus = (WAChoice*)self.window.firstResponder;
    for (NSView* child in self.subviews) [child setAccessibilityHidden:YES];
    [self addSubview:_overlay positioned:NSWindowAbove relativeTo:nil];

    const int lang = _language;
    auto text = [self, lang](NSString* title, NSRect rect, CGFloat size, unsigned rgb) {
        WADotLabel* view = (WADotLabel*)label(_overlay, title, rect, size, rgb);
        view.font = storyFont(size, lang);
        view.dotLanguage = lang;
        return view;
    };
    NSString* heading = kind == details ? local(lang, @"음향 변화", @"音の変化", @"Sound changes") : [self titleFor:kind];
    text(heading, NSMakeRect(94, 54, 452, 28), 16, rim);

    if (kind == places || kind == characters) {
        const bool isPlace = kind == places;
        const NSInteger count = isPlace ? 7 : 4;
        const NSInteger base = isPlace ? placeBase : characterBase;
        const CGFloat line = isPlace ? 39 : 47;
        for (NSInteger index = 0; index < count; ++index) {
            const char* title = isPlace ? waifu::placeName(int(index), lang) : waifu::characterName(int(index), lang);
            WAChoice* choice = [self addChoice:[NSString stringWithUTF8String:title] command:base + index
                                           rect:NSMakeRect(94, 101 + index * line, 452, line - 3) to:_overlay];
            choice.showsMarker = YES;
            if (isPlace) choice.pixelImage = WAIcon(int(index));
        }
    } else if (kind == settings) {
        text(local(lang, @"음향 변화 안내 표시 시간", @"音の変化の表示時間", @"Sound notice duration"),
             NSMakeRect(94, 102, 452, 26), 14, muted);
        for (NSInteger seconds = 1; seconds <= 10; ++seconds) {
            NSString* unit = local(lang, @"초", @"秒", @" s");
            NSString* title = [NSString stringWithFormat:@"%ld%@", (long)seconds, unit];
            const CGFloat x = 94 + (seconds - 1) % 5 * 92;
            const CGFloat y = 136 + (seconds - 1) / 5 * 43;
            WAChoice* choice = [self addChoice:title command:secondsBase + seconds
                                           rect:NSMakeRect(x, y, 84, 34) to:_overlay];
            choice.framed = YES;
        }
        text(local(lang, @"언어", @"言語", @"Language"), NSMakeRect(94, 241, 452, 26), 14, muted);
        NSArray<NSString*>* languages = @[@"한국어", @"日本語", @"English"];
        for (NSInteger i = 0; i < NSInteger(languages.count); ++i) {
            WAChoice* choice = [self addChoice:languages[i] command:languageBase + i
                                           rect:NSMakeRect(94 + i * 154, 276, 144, 34) to:_overlay];
            choice.framed = YES;
        }
    } else {
        NSTextField* summary = text(string(_event.message), NSMakeRect(94, 101, 452, 57), 14, amber);
        summary.maximumNumberOfLines = 3;
        summary.lineBreakMode = NSLineBreakByWordWrapping;
        text(local(lang, @"파라미터", @"パラメーター", @"Parameter"), NSMakeRect(94, 164, 220, 22), 14, innerRim);
        text(local(lang, @"변경 전", @"変更前", @"Before"), NSMakeRect(322, 164, 99, 22), 14, innerRim);
        text(local(lang, @"변경 후", @"変更後", @"After"), NSMakeRect(435, 164, 104, 22), 14, innerRim);
        CGFloat y = 195;
        for (const waifu::Detail& row : waifu::detailRows(_event)) {
            text(string(row.name), NSMakeRect(94, y, 221, 27), 14, rim);
            text([self formatValue:row.before unit:row.unit], NSMakeRect(322, y, 108, 27), 14, muted);
            text([self formatValue:row.after unit:row.unit], NSMakeRect(435, y, 105, 27), 14, rim);
            y += 32;
        }
    }
    WAChoice* close = [self addChoice:[self titleFor:closePanel] command:closePanel
                                   rect:NSMakeRect(442, 386, 104, 34) to:_overlay];
    close.framed = YES;
    [self wireKeys:_overlayChoices];
    [self reflectState];
    WAChoice* first = _overlayChoices.firstObject;
    for (WAChoice* choice in _overlayChoices) {
        if (choice.chosen) {
            first = choice;
            break;
        }
    }
    [self.window makeFirstResponder:first];
}

- (NSString*)formatValue:(double)value unit:(const std::string&)unit {
    NSNumberFormatter* formatter = [[NSNumberFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:local(_language, @"ko_KR", @"ja_JP", @"en_US")];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    formatter.minimumFractionDigits = 0;
    formatter.maximumFractionDigits = 3;
    NSString* number = [formatter stringFromNumber:@(value)];
    if (unit == ":1") return [number stringByAppendingString:@":1"];
    return unit.empty() ? number : [NSString stringWithFormat:@"%@ %@", number, string(unit)];
}

- (void)hidePanel {
    if (!_overlay) return;
    _panelKind = 0;
    [_overlay removeFromSuperview];
    _overlay = nil;
    _overlayChoices = nil;
    for (NSView* child in self.subviews) [child setAccessibilityHidden:NO];
    [self.window makeFirstResponder:(_previousFocus && !_previousFocus.hidden) ? _previousFocus : self];
    _previousFocus = nil;
}
@end

// Keep the real AppKit controls in the hierarchy for hit testing, keyboard focus,
// and accessibility.  This transparent-to-input surface displays their common
// 640 x 480 raster above them.
@interface WAPixelSurface : NSView
@property(nonatomic, strong) NSImage* image;
@end

@implementation WAPixelSurface
- (BOOL)isFlipped { return YES; }
- (NSView*)hitTest:(NSPoint)point { return nil; }
- (BOOL)isAccessibilityElement { return NO; }
- (void)drawRect:(NSRect)dirtyRect {
    [NSGraphicsContext.currentContext setImageInterpolation:NSImageInterpolationNone];
    drawPixels(self.image, self.bounds);
}
@end

@interface WAPixelContainer : NSView
- (instancetype)initWithUnit:(AudioUnit)unit;
@end

@implementation WAPixelContainer {
    WAGameView* _game;
    WAPixelSurface* _surface;
    NSBitmapImageRep* _bitmap;
}
- (instancetype)initWithUnit:(AudioUnit)unit {
    self = [super initWithFrame:NSMakeRect(0, 0, width, height)];
    if (!self) return nil;
    _game = [[WAGameView alloc] initWithUnit:unit];
    [self addSubview:_game];
    _surface = [[WAPixelSurface alloc] initWithFrame:self.bounds];
    [self addSubview:_surface positioned:NSWindowAbove relativeTo:_game];
    _bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil pixelsWide:640 pixelsHigh:480
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
        bytesPerRow:0 bitsPerPixel:32];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:)
                                              name:@"WAPixelRefresh" object:_game];
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)dirtyRect { fill(self.bounds, dark); }
- (void)layout {
    [super layout];
    NSRect backing = [self convertRectToBacking:self.bounds];
    CGFloat scale = floor(std::min(backing.size.width / width, backing.size.height / height));
    // If the host provides less than one physical pixel per logical pixel,
    // retain the whole scene; integer scaling is then physically impossible.
    if (scale < 1) scale = std::min(backing.size.width / width, backing.size.height / height);
    if (scale <= 0) return;
    NSRect pixels = NSMakeRect(round(NSMidX(backing) - width * scale / 2),
                               round(NSMidY(backing) - height * scale / 2), width * scale, height * scale);
    NSRect frame = [self convertRectFromBacking:pixels];
    _game.frame = frame;
    _game.bounds = NSMakeRect(0, 0, width, height);
    _surface.frame = frame;
    _surface.bounds = NSMakeRect(0, 0, width, height);
}
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    self.needsLayout = YES;
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (!self.window) return;
    self.needsLayout = YES;
    [self capture];
}
- (void)refresh:(NSNotification*)notification { [self capture]; }
- (void)capture {
    if (!_bitmap || !self.window) return;
    [_game cacheDisplayInRect:_game.bounds toBitmapImageRep:_bitmap];
    NSImage* image = [[NSImage alloc] initWithSize:NSMakeSize(width, height)];
    [image addRepresentation:_bitmap];
    _surface.image = image;
    _surface.needsDisplay = YES;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end

@interface WAViewFactory : NSObject <AUCocoaUIBase>
@end

@implementation WAViewFactory
- (unsigned)interfaceVersion { return 0; }
- (NSString*)description { return [@"Visual Novel VocalChain" copy]; }
- (NSView*)uiViewForAudioUnit:(AudioUnit)unit withSize:(NSSize)preferredSize {
    return [[WAPixelContainer alloc] initWithUnit:unit];
}
@end
