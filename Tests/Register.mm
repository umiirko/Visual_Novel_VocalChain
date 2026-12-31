#import <AudioToolbox/AudioToolbox.h>
#include "../Sources/Contract.hpp"
#include "Check.hpp"
#include <cstdio>

extern "C" AudioComponentPlugInInterface* WaifuFactory(const AudioComponentDescription*);

int main() {
    AudioComponentDescription description{'aufx', 'WfA1', 'Wafu', 0, 0};
    constexpr UInt32 expectedVersion = 0x00030000;
    const auto component = AudioComponentRegister(&description, CFSTR("Visual Novel VocalChain: 독립 등록 검증"),
                                                   expectedVersion, WaifuFactory);
    CHECK(component);
    UInt32 version = 0;
    CHECK(AudioComponentGetVersion(component, &version) == noErr);
    CHECK(version == expectedVersion);

    AudioUnit unit = nullptr;
    CHECK(AudioComponentInstanceNew(component, &unit) == noErr);
    CHECK(AudioUnitInitialize(unit) == noErr);
    constexpr auto scope = kAudioUnitScope_Global;
    CFPropertyListRef saved = nullptr;
    UInt32 size = sizeof(saved);
    CHECK(AudioUnitGetProperty(unit, kAudioUnitProperty_ClassInfo, scope, 0, &saved, &size) == noErr);
    CHECK(AudioUnitSetParameter(unit, waifu::Place, scope, 0, 5, 0) == noErr);
    CHECK(AudioUnitSetProperty(unit, kAudioUnitProperty_ClassInfo, scope, 0, &saved, size) == noErr);
    float place = -1;
    CHECK(AudioUnitGetParameter(unit, waifu::Place, scope, 0, &place) == noErr);
    CHECK(place == 0);
    CFRelease(saved);
    CHECK(AudioUnitUninitialize(unit) == noErr);
    CHECK(AudioComponentInstanceDispose(unit) == noErr);
    std::puts("AU 3.0 독립 등록과 기본 상태 복원 통과");
}
