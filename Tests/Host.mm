#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>

#include "../Sources/Contract.hpp"
#include "../Sources/OutputGuard.hpp"
#include <algorithm>
#include <dlfcn.h>
#include <array>
#include <chrono>
#include <cmath>
#include <cstddef>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <vector>

extern "C" AudioComponentPlugInInterface* WaifuFactory(const AudioComponentDescription*);

namespace {
using namespace waifu;
constexpr UInt32 blockSize = 256;
constexpr auto global = kAudioUnitScope_Global;
constexpr auto input = kAudioUnitScope_Input;
constexpr auto output = kAudioUnitScope_Output;

void require(bool condition, const char* step) {
    if (condition) return;
    std::fprintf(stderr, "검증 실패 — %s\n", step);
    std::exit(1);
}

void ok(OSStatus status, const char* step) {
    if (status == noErr) return;
    std::fprintf(stderr, "검증 실패 — %s (%d)\n", step, static_cast<int>(status));
    std::exit(1);
}

struct Format {
    Float64 rate;
    UInt32 channels;
    bool interleaved;

    AudioStreamBasicDescription stream() const {
        const auto flags = kAudioFormatFlagsNativeFloatPacked |
            (interleaved ? 0 : kAudioFormatFlagIsNonInterleaved);
        const UInt32 stride = sizeof(float) * (interleaved ? channels : 1);
        return {rate, kAudioFormatLinearPCM, static_cast<UInt32>(flags),
                stride, 1, stride, channels, 32, 0};
    }

    UInt32 bufferCount() const { return interleaved ? 1 : channels; }
};

struct BufferList {
    UInt32 count = 0;
    AudioBuffer buffers[2]{};

    AudioBufferList* list() { return reinterpret_cast<AudioBufferList*>(this); }
};
static_assert(offsetof(BufferList, buffers) == offsetof(AudioBufferList, mBuffers));

float* sample(AudioBufferList* list, const Format& format, UInt32 channel, UInt32 frame) {
    auto* data = static_cast<float*>(list->mBuffers[format.interleaved ? 0 : channel].mData);
    return data + (format.interleaved ? frame * format.channels + channel : frame);
}

enum class Signal { Silence, Noise, Impulse, Constant, Sweep, DetunedTone, StressHigh, StressTone, StressImpulse };

struct Source {
    Format format;
    Signal signal = Signal::Silence;
    Float64 impulseTime = 0;
    uint32_t seed = 0x44ae7225;
    std::array<std::array<float, blockSize>, 2> last{};

    float generate(UInt32 channel, Float64 time) {
        switch (signal) {
            case Signal::Silence: return 0;
            case Signal::Impulse: return time == impulseTime && channel == 0 ? 0.6f : 0;
            case Signal::Constant: return 0.15f;
            case Signal::StressHigh: return float(.9 * std::sin(6.283185307179586 * 10000 * time / format.rate));
            case Signal::StressTone: return float(.9 * std::sin(6.283185307179586 * 440 * time / format.rate));
            case Signal::StressImpulse: return (static_cast<long>(time) % 4000 == 0) ? .9f : 0.f;
            case Signal::Sweep: {
                const double seconds = time / format.rate;
                const double rate = std::log(1000.0) / 2.0;
                const double phase = 6.283185307179586 * 20 * std::expm1(rate * seconds) / rate;
                return float((channel ? 0.18 : 0.25) * std::sin(phase));
            }
            case Signal::DetunedTone: {
                const auto phase = 6.283185307179586 * 446 * time / format.rate;
                return static_cast<float>(0.36 * std::sin(phase) + 0.12 * std::sin(2 * phase));
            }
            case Signal::Noise:
                seed = seed * 1664525u + 1013904223u;
                return 0.72f * (static_cast<float>(seed >> 8) / 8388608.0f - 1.0f);
        }
        return 0;
    }

    static OSStatus render(void* context, AudioUnitRenderActionFlags* flags,
                           const AudioTimeStamp* time, UInt32, UInt32 frames,
                           AudioBufferList* data) {
        auto& self = *static_cast<Source*>(context);
        if (frames > blockSize || data->mNumberBuffers != self.format.bufferCount()) return paramErr;
        for (UInt32 frame = 0; frame < frames; ++frame) {
            for (UInt32 channel = 0; channel < self.format.channels; ++channel) {
                const auto value = self.generate(channel, time->mSampleTime + frame);
                self.last[channel][frame] = value;
                *sample(data, self.format, channel, frame) = value;
            }
        }
        if (self.signal == Signal::Silence) *flags |= kAudioUnitRenderAction_OutputIsSilence;
        return noErr;
    }
};

struct Host {
    AudioUnit unit = nullptr;
    Source source;
    Format destination;
    Float64 timeline = 0;
    BufferList target;
    alignas(16) std::array<std::array<float, blockSize * 2>, 2> outputStorage{};
    AudioUnitRenderActionFlags renderFlags = 0;

    Host(AudioComponent component, Format from, Format to)
        : source{from}, destination(to) {
        ok(AudioComponentInstanceNew(component, &unit), "AU 인스턴스 생성");
        configure(from, to);
    }

    ~Host() {
        ok(AudioUnitUninitialize(unit), "AU 비활성화");
        ok(AudioComponentInstanceDispose(unit), "AU 인스턴스 종료");
    }

    void configure(Format from, Format to) {
        ok(AudioUnitUninitialize(unit), "형식 변경 전 AU 비활성화");
        source.format = from;
        destination = to;
        setProperty(kAudioUnitProperty_StreamFormat, input, from.stream());
        setProperty(kAudioUnitProperty_StreamFormat, output, to.stream());
        setProperty(kAudioUnitProperty_MaximumFramesPerSlice, global, blockSize);
        setProperty(kAudioUnitProperty_SetRenderCallback, input, AURenderCallbackStruct{Source::render, &source});
        ok(AudioUnitInitialize(unit), "AU 활성화");
        timeline = 0;
    }

    template<class T>
    void setProperty(AudioUnitPropertyID id, AudioUnitScope scope, const T& value) {
        ok(AudioUnitSetProperty(unit, id, scope, 0, &value, sizeof(value)), "AU 속성 기록");
    }

    template<class T>
    T getProperty(AudioUnitPropertyID id, AudioUnitScope scope) {
        T value{};
        UInt32 size = sizeof(value);
        ok(AudioUnitGetProperty(unit, id, scope, 0, &value, &size), "AU 속성 조회");
        require(size == sizeof(value), "AU 속성 크기");
        return value;
    }

    void set(AudioUnitParameterID id, float value) {
        ok(AudioUnitSetParameter(unit, id, global, 0, value, 0), "AU 파라미터 기록");
    }

    float get(AudioUnitParameterID id) {
        float value = -1;
        ok(AudioUnitGetParameter(unit, id, global, 0, &value), "AU 파라미터 조회");
        return value;
    }

    void reset() {
        ok(AudioUnitReset(unit, global, 0), "DSP 초기화");
        timeline = 0;
    }

    void render(UInt32 frames = blockSize, bool pluginBuffers = false) {
        target.count = destination.bufferCount();
        for (UInt32 index = 0; index < target.count; ++index) {
            const auto channels = destination.interleaved ? destination.channels : 1;
            target.buffers[index] = {channels, UInt32(frames * channels * sizeof(float)),
                                    pluginBuffers ? nullptr : outputStorage[index].data()};
        }
        AudioTimeStamp stamp{};
        stamp.mFlags = kAudioTimeStampSampleTimeValid;
        stamp.mSampleTime = timeline;
        renderFlags = 0;
        ok(AudioUnitRender(unit, &renderFlags, &stamp, 0, frames, target.list()), "AU 렌더링");
        timeline += frames;
    }

    float at(UInt32 channel, UInt32 frame) {
        return *sample(target.list(), destination, channel, frame);
    }
};

void testFormats(AudioComponent component) {
    for (const bool interleaved : {false, true}) {
        for (const auto layout : {std::array<UInt32, 2>{1, 1}, {1, 2}, {2, 2}}) {
            Host host(component, {44100, layout[0], interleaved}, {44100, layout[1], interleaved});
            for (const double rate : {44100.0, 48000.0, 96000.0}) {
                host.configure({rate, layout[0], interleaved}, {rate, layout[1], interleaved});
                require(host.getProperty<Float64>(kAudioUnitProperty_SampleRate, input) == rate,
                        "입력 샘플레이트");
                require(host.getProperty<Float64>(kAudioUnitProperty_SampleRate, output) == rate,
                        "출력 샘플레이트");
                host.source.signal = Signal::Noise;
                host.setProperty(kAudioUnitProperty_BypassEffect, global, UInt32(1));
                const auto latencySamples = std::lround(rate * host.getProperty<Float64>(kAudioUnitProperty_Latency, global));
                const int frames = 173;
                std::array<std::vector<float>,2> history;
                for (int block=0; block*frames < latencySamples + 2*frames; ++block) {
                    host.render(frames, true);
                    for (UInt32 ch = 0; ch < layout[0]; ++ch)
                        for (int i=0; i<frames; ++i) history[ch].push_back(host.source.last[ch][i]);
                    for (UInt32 ch = 0; ch < layout[1]; ++ch) {
                        const auto& input = history[layout[0] == 1 ? 0 : ch];
                        for (int i=0; i<frames; ++i) {
                            const long t = block*frames+i-latencySamples;
                            require(host.at(ch,i) == (t>=0 ? input[t] : 0.f), "aligned bypass and mono duplication");
                        }
                    }
                }
                host.setProperty(kAudioUnitProperty_BypassEffect, global, UInt32(0));
                host.reset();
                double sum = 0;
                float peak = 0;
                for (int block = 0; block < 210; ++block) {
                    host.set(Hug, block % 2);
                    host.set(Time, block % 3 / 2.0f);
                    host.set(Warmth, block % 2);
                    host.set(Place, block % 7);
                    host.set(Pan, block % 3 / 2.0f);
                    host.render();
                    for (UInt32 ch = 0; ch < layout[1]; ++ch) {
                        for (UInt32 i = 0; i < blockSize; ++i) {
                            const float value = host.at(ch, i);
                            require(std::isfinite(value), "노이즈 처리 중 유한한 출력");
                            sum += double(value) * value;
                            peak = std::max(peak, std::abs(value));
                        }
                    }
                }
                require(sum > 1 && peak < 1, "노이즈 출력 에너지와 피크");
                host.source.signal = Signal::Silence;
                host.reset();
                host.render();
                require(host.renderFlags & kAudioUnitRenderAction_OutputIsSilence, "초기화 직후 무음 플래그");
                for (UInt32 ch = 0; ch < layout[1]; ++ch) {
                    for (UInt32 i = 0; i < blockSize; ++i) require(host.at(ch, i) == 0, "초기화 직후 무음 샘플");
                }
                std::printf("%.0f Hz %u→%u %s 노이즈 피크 %.4f\n", rate, layout[0], layout[1],
                            interleaved ? "교차 배열" : "채널별 배열", peak);
            }
        }
    }
}

void testState(AudioComponent component) {
    Host original(component, {48000, 2, false}, {48000, 2, false});
    Host restored(component, {48000, 2, false}, {48000, 2, false});
    std::array<AudioUnitParameterID, Count> ids{};
    for(unsigned i=0;i<Count;++i) ids[i]=i;
    require(original.getProperty<std::array<AudioUnitParameterID, Count>>(kAudioUnitProperty_ParameterList,
                                                                         global) == ids,
            "기존 호스트 파라미터 번호와 새 파라미터 순서");
    std::array<float,Count> values{};
    original.set(Character,2);
    const float fields[]={.72f,.12f,.42f,6,.33f,8,.64f,1,2,1,7750,4,2,.7f,35};
    for(unsigned i=0;i<15;++i) original.set(i,fields[i]);
    original.set(slot(1,Hug),.41f);
    for(unsigned i=0;i<Count;++i) values[i]=original.get(i);
    original.setProperty(kAudioUnitProperty_BypassEffect, global, UInt32(1));
    const auto state = original.getProperty<CFPropertyListRef>(kAudioUnitProperty_ClassInfo, global);
    require(state && CFGetTypeID(state) == CFDictionaryGetTypeID(), "세션 상태 생성");
    const auto stateDictionary = static_cast<CFDictionaryRef>(state);
    const auto data = static_cast<CFDataRef>(CFDictionaryGetValue(stateDictionary, CFSTR(kAUPresetDataKey)));
    require(data && CFGetTypeID(data) == CFDataGetTypeID(), "버전 3 세션 데이터 생성");
    require(CFDataGetLength(data) == (Count + 2) * sizeof(UInt32), "버전 3 데이터 길이");
    UInt32 version = 0;
    CFDataGetBytes(data, CFRangeMake(0, sizeof(version)), reinterpret_cast<UInt8*>(&version));
    require(CFSwapInt32BigToHost(version) == 3, "버전 3 데이터 헤더");
    const auto legacy = CFDictionaryCreateMutableCopy(nullptr, 0, stateDictionary);
    require(legacy != nullptr, "구버전 세션 시험 데이터 사전 생성");
    const auto serialized = CFPropertyListCreateData(nullptr, state, kCFPropertyListBinaryFormat_v1_0, 0, nullptr);
    CFRelease(state);
    require(serialized != nullptr, "세션 상태 직렬화");
    const auto decoded = CFPropertyListCreateWithData(nullptr, serialized, kCFPropertyListImmutable,
                                                       nullptr, nullptr);
    CFRelease(serialized);
    require(decoded != nullptr, "세션 상태 역직렬화");
    restored.setProperty(kAudioUnitProperty_ClassInfoFromDocument, global, decoded);
    CFRelease(decoded);
    for (UInt32 id = 0; id < values.size(); ++id) require(restored.get(id) == values[id], "파라미터 복원");
    require(restored.getProperty<UInt32>(kAudioUnitProperty_BypassEffect, global) == 1, "바이패스 복원");

    CFPropertyListRef malformed = CFSTR("invalid");
    require(AudioUnitSetProperty(restored.unit, kAudioUnitProperty_ClassInfo, global, 0,
                                 &malformed, sizeof(malformed)) == kAudioUnitErr_InvalidPropertyValue,
            "잘못된 세션 상태 거부");
    for (UInt32 id = 0; id < values.size(); ++id) require(restored.get(id) == values[id], "잘못된 상태 입력 뒤 값 유지");
    require(AudioUnitSetParameter(restored.unit, Hug, global, 0,
                                  std::numeric_limits<float>::quiet_NaN(), 0) == kAudioUnitErr_InvalidParameterValue,
            "유한하지 않은 파라미터 거부");
    restored.set(Pan, 3);
    require(restored.get(Pan) == 1, "범위를 넘은 파라미터 제한");

    const auto setLegacyData = [&](UInt32 dataVersion, const std::array<float, 6>& fields) {
        // Version 1: big-endian version, six binary32 parameter words and bypass.
        std::array<UInt32, 8> words{};
        words.front() = CFSwapInt32HostToBig(dataVersion);
        for (std::size_t id = 0; id < fields.size(); ++id) {
            UInt32 bits = 0;
            std::memcpy(&bits, &fields[id], sizeof(bits));
            words[id + 1] = CFSwapInt32HostToBig(bits);
        }
        words.back() = CFSwapInt32HostToBig(0);
        const auto blob = CFDataCreate(nullptr, reinterpret_cast<const UInt8*>(words.data()), sizeof(words));
        require(blob != nullptr, "버전 1 시험 데이터 생성");
        CFDictionarySetValue(legacy, CFSTR(kAUPresetDataKey), blob);
        CFRelease(blob);
    };
    constexpr std::array<float, 6> legacyFields{0.83f, 0.5f, 0.39f, 5, 0.27f, 7};
    CFPropertyListRef legacyState = legacy;
    setLegacyData(2, legacyFields);
    require(AudioUnitSetProperty(restored.unit, kAudioUnitProperty_ClassInfo, global, 0,
                                 &legacyState, sizeof(legacyState)) == kAudioUnitErr_InvalidPropertyValue,
            "구버전 길이의 버전 2 세션 데이터 거부");
    require(restored.get(Character) == values[Character] && restored.get(Pin) == values[Pin],
            "잘못된 버전 거부 후 캐릭터와 머리핀 상태 유지");
    std::array<UInt32,12> old{};
    old[0]=CFSwapInt32HostToBig(2);
    for(int i=0;i<10;++i) {
        UInt32 bits;
        std::memcpy(&bits,&values[i],4);
        old[i+1]=CFSwapInt32HostToBig(bits);
    }
    auto v2=CFDataCreate(nullptr,reinterpret_cast<UInt8*>(old.data()),sizeof(old));
    CFDictionarySetValue(legacy,CFSTR(kAUPresetDataKey),v2);
    CFRelease(v2);
    restored.setProperty(kAudioUnitProperty_ClassInfoFromDocument,global,legacyState);
    for(int i=0;i<10;++i) require(restored.get(i)==values[i],"2.1.4 복원");
    require(restored.get(Mask)==4 && restored.get(slot(2,Pan))==values[Pan],"2.1.4 단일 캐릭터");
    for (const auto& time : {std::array<float, 2>{0, 0}, {0.5f, 18.f / 23}, {1, 12.f / 23}}) {
        auto fields = legacyFields;
        fields[Time] = time[0];
        setLegacyData(1, fields);
        restored.setProperty(kAudioUnitProperty_ClassInfoFromDocument, global, legacyState);
        fields[Time] = time[1];
        for (UInt32 id = 0; id < fields.size(); ++id)
            require(restored.get(id) == fields[id], "버전 1 파라미터와 시간대 매핑 복원");
        for (UInt32 id = Stroke; id < Bank; ++id) {
            AudioUnitParameterInfo info{};
            UInt32 size = sizeof(info);
            ok(AudioUnitGetProperty(restored.unit, kAudioUnitProperty_ParameterInfo, global, id,
                                    &info, &size), "추가 파라미터 기본값 조회");
            require(restored.get(id) == info.defaultValue, "버전 1 세션에서 추가 파라미터 기본값 복원");
            if (info.flags & kAudioUnitParameterFlag_CFNameRelease) CFRelease(info.cfNameString);
        }
        require(restored.getProperty<UInt32>(kAudioUnitProperty_BypassEffect, global) == 0,
                "버전 1 바이패스 복원");
    }
    CFRelease(legacy);
    std::puts("세션 버전 1·2→3 호환, 버전 3 직렬화와 새 인스턴스 복원 및 잘못된 입력 처리 통과");
}

struct Automation {
    AudioUnit unit;
    std::array<AudioUnitParameterEvent, 2> events;
    unsigned preCalls = 0;
    unsigned postCalls = 0;

    static OSStatus notify(void* context, AudioUnitRenderActionFlags* flags,
                           const AudioTimeStamp*, UInt32, UInt32, AudioBufferList*) {
        auto& self = *static_cast<Automation*>(context);
        if (*flags & kAudioUnitRenderAction_PostRender) ++self.postCalls;
        if (!(*flags & kAudioUnitRenderAction_PreRender)) return noErr;
        ++self.preCalls;
        return AudioUnitScheduleParameters(self.unit, self.events.data(), self.events.size());
    }
};

void testAutomation(AudioComponent component) {
    Host baseline(component, {48000, 2, false}, {48000, 2, false});
    Host changing(component, {48000, 2, false}, {48000, 2, false});
    baseline.source.signal = changing.source.signal = Signal::DetunedTone;
    baseline.set(Place, 2);
    changing.set(Place, 2);
    for (int block = 0; block < 16; ++block) { baseline.render(); changing.render(); }
    Automation automation{changing.unit, {}};
    auto& pan = automation.events[0];
    pan.parameter = Pan;
    pan.eventType = kParameterEvent_Ramped;
    pan.eventValues.ramp = {64, 128, 0.5f, 1};
    auto& place = automation.events[1];
    place.parameter = Place;
    place.eventType = kParameterEvent_Immediate;
    place.eventValues.immediate = {230, 6};

    ok(AudioUnitAddRenderNotify(changing.unit, Automation::notify, &automation), "자동화 렌더 알림 등록");
    baseline.render();
    changing.render();
    ok(AudioUnitRemoveRenderNotify(changing.unit, Automation::notify, &automation), "자동화 렌더 알림 해제");
    require(automation.preCalls == 1 && automation.postCalls == 1, "렌더 전후 알림 1회씩 수신");
    for (UInt32 i = 0; i < 64; ++i) {
        require(baseline.at(0, i) == changing.at(0, i) && baseline.at(1, i) == changing.at(1, i),
                "예약 자동화 시작 전 샘플 일치");
    }
    require(changing.get(Pan) == 1 && changing.get(Place) == 6, "렌더 후 자동화 값 게시");
    require(std::abs(changing.at(0, 200)) < std::abs(baseline.at(0, 200)) - 0.0001f &&
            changing.at(1, 200) == baseline.at(1, 200), "램프 자동화의 실제 스테레오 이동");
    for (int block = 0; block < 12; ++block) changing.render();
    require(std::abs(changing.at(1, 255)) > std::abs(changing.at(0, 255)) + 0.05f, "Pan 스무딩 후 스테레오 이동 유지");

    changing.set(Pan, 0.5f);
    ok(AudioUnitSetParameter(changing.unit, Pan, global, 0, 0, 160), "오프셋 파라미터 예약");
    changing.render();
    require(changing.get(Pan) == 0, "오프셋 파라미터 값 게시");
    // A single scheduled ramp must continue across render calls and a later
    // direct change must cancel it rather than being overwritten next block.
    changing.set(Pan, 0);
    AudioUnitParameterEvent longRamp{};
    longRamp.scope=global; longRamp.parameter=Pan; longRamp.eventType=kParameterEvent_Ramped;
    longRamp.eventValues.ramp={0, 768, 0, 1};
    ok(AudioUnitScheduleParameters(changing.unit,&longRamp,1), "긴 램프 예약");
    changing.render();
    require(changing.get(Pan)>.30f && changing.get(Pan)<.35f,"첫 버퍼 램프 진행");
    changing.render();
    require(changing.get(Pan)>.63f && changing.get(Pan)<.68f,"두 번째 버퍼 램프 지속");
    changing.render(); changing.render();
    require(changing.get(Pan)==1.f,"여러 버퍼 램프 완료");
    ok(AudioUnitScheduleParameters(changing.unit,&longRamp,1), "취소할 램프 예약");
    changing.render(); changing.set(Pan,.75f); changing.render();
    require(changing.get(Pan)==.75f,"직접 변경으로 진행 중 램프 취소");

    AudioUnitParameterEvent batch[3]{};
    for(auto& e:batch) { e.scope=global; e.eventType=kParameterEvent_Immediate; }
    batch[0].parameter=Hug; batch[0].eventValues.immediate={0,.7f};
    batch[1].parameter=Character; batch[1].eventValues.immediate={0,2};
    batch[2].parameter=Mask; batch[2].eventValues.immediate={0,5};
    ok(AudioUnitScheduleParameters(changing.unit,batch,3),"동일 샘플의 캐릭터와 속성 예약");
    changing.render();
    require(changing.get(Character)==2 && changing.get(slot(2,Hug))==.7f,"캐릭터 선택 후 같은 샘플의 속성 적용");

    AudioUnitParameterEvent manual{};
    manual.scope=global; manual.parameter=slot(2,DeessHz); manual.eventType=kParameterEvent_Ramped;
    manual.eventValues.ramp={0,512,4000,8000};
    ok(AudioUnitScheduleParameters(changing.unit,&manual,1),"캐릭터 수동 파라미터 램프 예약");
    changing.render(); changing.render(); changing.render();
    require(changing.get(slot(2,DeessHz))==8000,"캐릭터 수동 파라미터 램프 완료");
    std::puts("렌더 알림의 램프 및 즉시 자동화와 샘플 오프셋 처리 통과");
}

struct LatencyListener {
    unsigned changes = 0;

    static void changed(void* context, AudioUnit, AudioUnitPropertyID id,
                        AudioUnitScope scope, AudioUnitElement element) {
        require(id == kAudioUnitProperty_Latency && scope == global && element == 0,
                "지연 알림 속성, 스코프 및 요소");
        ++static_cast<LatencyListener*>(context)->changes;
    }
};

void testLatency(AudioComponent component) {
    for (const double rate : {44100.0, 48000.0, 96000.0}) {
        Host host(component, {rate, 2, false}, {rate, 2, false});
        const auto latency = [&]() { return host.getProperty<Float64>(kAudioUnitProperty_Latency, global); };
        const auto delay = std::lround(rate * 0.032)+std::lround(rate*.016);
        LatencyListener listener;
        ok(AudioUnitAddPropertyListener(host.unit, kAudioUnitProperty_Latency, LatencyListener::changed,
                                       &listener), "latency listener");
        require(std::lround(rate * latency()) == delay, "fixed latency at initialization");
        for (const bool offline : {false,true}) for (int pin=0; pin<2; ++pin) for(int bypass=0;bypass<2;++bypass) {
            host.setProperty(kAudioUnitProperty_OfflineRender,global,UInt32(offline));
            host.set(Pin, pin);
            host.setProperty(kAudioUnitProperty_BypassEffect, global, UInt32(bypass));
            require(std::lround(rate * latency()) == delay, "constant reported latency across pin/bypass/offline");
            host.reset(); host.source.signal=Signal::Impulse;
            host.source.impulseTime = 0;
            long firstOutput = -1;
            while (host.timeline < delay + 2*blockSize) {
                const long start = static_cast<long>(host.timeline); host.render();
                for (UInt32 i=0; i<blockSize; ++i)
                    if (firstOutput < 0 && std::abs(host.at(0,i))>.001f) firstOutput=start+i;
            }
            require(firstOutput==delay, "reported and actual fixed impulse latency agree");
        }
        host.setProperty(kAudioUnitProperty_BypassEffect,global,UInt32(0));
        host.set(Pin,1); host.source.signal=Signal::Silence;
        for (int i=0;i<12;++i) {
            ok(AudioUnitSetParameter(host.unit,Pin,global,0,i%2,127),"scheduled pitch toggle"); host.render();
            require(host.get(Pin)==i%2 && std::lround(rate*latency())==delay,"automated toggle preserves latency");
        }
        require(listener.changes==0,"no render-thread latency notification during toggles");
        ok(AudioUnitRemovePropertyListenerWithUserData(host.unit,kAudioUnitProperty_Latency,LatencyListener::changed,&listener),"remove listener");
        std::printf("%.0f Hz: fixed PDC %ld samples; 8 pin/bypass/offline modes and 12 automation toggles passed\n",rate,delay);
    }
}

void testSweep(AudioComponent component) {
    Host host(component, {48000, 2, false}, {48000, 2, false});
    host.source.signal = Signal::Sweep;
    for (int character = 0; character < 4; ++character) {
        host.reset();
        host.set(Character, character);
        host.set(Place, 4);
        host.set(Hug, 1);
        host.set(Stroke, 1);
        host.set(Warmth, 1);
        host.set(Pin, 1);
        float peak = 0;
        for (int i=0;i<375;i++) {
            host.render();
            for (UInt32 index=0; index<blockSize; ++index) {
                for (UInt32 ch=0;ch<2;ch++) {
                    const float sample = host.at(ch,index);
                    require(std::isfinite(sample), "스윕 유한 출력");
                    peak=std::max(peak,std::abs(sample));
                }
            }
        }
        require(peak>.05 && peak<1, "스윕 출력 레벨");
        std::printf("20 Hz ~ 20 kHz 스윕 캐릭터 %d 피크 %.4f\n", character, peak);
    }
}

void testEnsemble(AudioComponent component) {
    Host h(component,{48000,2,false},{48000,2,false});
    h.set(Mask,0); h.source.signal=Signal::Impulse;
    for(int b=0;b<12;++b) {
        h.render();
        for(int i=0;i<blockSize;++i) require(h.at(0,i)==(b*blockSize+i==2304?.6f:0.f),"전체 해제 원음");
    }
    for(int n=1;n<=4;++n) {
        h.set(Mask,(1<<n)-1);h.set(Place,4);h.reset();
        h.source.signal=Signal::Silence;
        for(int i=0;i<90;++i) h.render();
        h.source.impulseTime=h.timeline; h.source.signal=Signal::Impulse;
        std::array<float,4> peaks{};
        std::array<int,4> positions{};
        for(int b=0;b<13;++b) {
            h.render();
            for(int k=0;k<blockSize;++k) {
                int t=b*blockSize+k;
                for(int i=0;i<n;++i) {
                    int center=2304+(n==1?0:-576+1152*i/(n-1));
                    if(std::abs(t-center)<48 && std::abs(h.at(0,k))>peaks[i]) {
                        peaks[i]=std::abs(h.at(0,k)); positions[i]=t;
                    }
                }
            }
        }
        for(int i=0;i<n;++i) {
            require(peaks[i]>.14f/n && peaks[i]<.8f/n,"경로별 임펄스 비중");
            std::printf("%d명 경로 %d 도착 %d samples, peak %.4f\n",n,i,positions[i],peaks[i]);
        }
    }
    h.source.signal=Signal::StressTone;
    for(int mask=1;mask<=15;++mask) {
        h.set(Mask,mask);
        for(int i=0;i<4;++i) if(mask&(1<<i)) {
            h.set(Character,i); h.set(PitchKey,i+1); h.set(Hug,.2f*i);
            for(float x:{0.f,.22f,.51f,.78f,1.f}) {
                h.set(Pan,x);h.render();
                for(int j=0;j<4;++j) if(j!=i && (mask&(1<<j)))
                    require(std::abs(h.get(Pan)-h.get(slot(j,Pan)))>=.2499f,"최소 간격");
                for(int k=0;k<blockSize;++k) require(std::abs(h.at(0,k))<=OutputGuard::ceiling,"합산 피크");
            }
            require(h.get(Pan)==1.f,"우측 끝 교환");
        }
    }
    auto data=h.getProperty<CFPropertyListRef>(kAudioUnitProperty_ClassInfo,global);
    h.set(Mask,0); h.set(PitchKey,10);
    h.setProperty(kAudioUnitProperty_ClassInfo,global,data);CFRelease(data);
    require(h.get(Mask)==15,"네 명 복원");
    for(int i=0;i<4;++i) {
        h.set(Character,i);
        require(h.get(PitchKey)==i+1 && h.get(Hug)==.2f*i,"독립 설정 복원");
    }
    ok(AudioUnitSetParameter(h.unit,Mask,global,0,5,127),"마스크 예약");
    h.render(); require(h.get(Mask)==5,"마스크 자동화");
    std::puts("전체 해제 원음, 15개 조합, 캐릭터 교환·독립 상태·자동화 통과");
}

void testOutputSafety(AudioComponent component) {
    Host host(component, {48000, 2, false}, {48000, 2, false});
    float maxPeak = 0;
    int count = 0;
    for (int c = 0; c < 4; ++c) for (int p = 0; p < 7; ++p)
    for (int h = 0; h < 2; ++h) for (int w = 0; w < 2; ++w)
    for (const auto sig : {Signal::StressHigh, Signal::StressTone, Signal::StressImpulse}) {
        host.set(Character, c); host.set(Place, p); host.set(Time, 12.f/23);
        host.set(Hug, h); host.set(Warmth, w); host.set(Pan, .5f);
        host.set(Stroke, 0); host.set(Pin, 0); host.reset();
        host.source.signal = sig;
        for (int block = 0; block < 375; ++block) {
            host.render();
            for (UInt32 ch = 0; ch < 2; ++ch) for (UInt32 i = 0; i < blockSize; ++i) {
                const float x = host.at(ch, i);
                require(std::isfinite(x) && std::abs(x) <= OutputGuard::ceiling + 1e-6f, "output peak guard");
                maxPeak = std::max(maxPeak, std::abs(x));
            }
        }
        ++count;
    }
    require(count == 336, "complete stress matrix");
    std::printf("Output guard: %d AU render cases, 0 over ceiling, max %.6f (%+.3f dBFS)\n", count, maxPeak, 20*std::log10(maxPeak));
}

void testImpulseAndSpeed(AudioComponent component) {
    Host host(component, {48000, 2, false}, {48000, 2, false});
    constexpr std::array<double, 7> reflectedEnergyFloor{1e-4, 1e-4, 1e-5, 1e-4, 1e-5, 1e-4, 1e-4};
    for (int place = 0; place < 7; ++place) {
        host.set(Place, place);
        host.reset();
        host.source.signal = Signal::Impulse;
        double reflectedEnergy = 0;
        for (int block = 0; block < 375; ++block) {
            if (block == 1) host.source.signal = Signal::Silence;
            host.render();
            for (UInt32 frame = 0; frame < blockSize; ++frame) {
                const auto left = host.at(0, frame);
                const auto right = host.at(1, frame);
                require(std::isfinite(left) && std::isfinite(right), "임펄스 반사음 유한성");
                if (block * blockSize + frame > 2304) reflectedEnergy += left * left + right * right;
            }
        }
        require(reflectedEnergy > reflectedEnergyFloor[place], "장소별 임펄스 잔향 확인");
        std::printf("장소 %d 임펄스 반사 에너지 %.7f\n", place, reflectedEnergy);
    }

    host.configure({96000, 2, false}, {96000, 2, false});
    host.source.signal = Signal::DetunedTone;
    host.set(Mask,15);
    for(int c=0;c<4;++c) host.set(slot(c,Pin),1);
    host.set(Hug, 1);
    host.set(Time, 1);
    host.set(Warmth, 1);
    host.set(Stroke, 1);
    host.set(Pin, 1);
    for (int block = 0; block < 64; ++block) host.render();
    constexpr int iterations = 2500;
    const auto begin = std::chrono::steady_clock::now();
    for (int block = 0; block < iterations; ++block) {
        host.set(Place, block % 7);
        host.set(Pan, block % 2);
        host.set(Character, (block / 12) % 4);
        host.render();
    }
    const double elapsed = std::chrono::duration<double>(std::chrono::steady_clock::now() - begin).count();
    const double realtime = blockSize * double(iterations) / 96000;
    require(elapsed < realtime, "단일 인스턴스의 평균 실시간 처리 예산");
    std::printf("96 kHz 네 경로 피치 보정 포함 단일 인스턴스 2,500블록 %.3f초 / 오디오 %.3f초 (평균 실시간 예산 %.2f%%)\n",
                elapsed, realtime, 100 * elapsed / realtime);
}
} // namespace

int main() {
    @autoreleasepool {
        AudioComponentDescription description{'aufx', 'WfA1', 'Wafu', 0, 0};
        const bool installed = std::getenv("WA_TEST_INSTALLED") != nullptr;
        auto factory=WaifuFactory;
        if(std::getenv("WA_LOCAL")) {
            auto binary=dlopen("build/WaifuAudio.component/Contents/MacOS/WaifuAudio",RTLD_NOW|RTLD_LOCAL);
            require(binary,"로컬 AU 바이너리 열기");
            factory=reinterpret_cast<decltype(factory)>(dlsym(binary,"WaifuFactory"));
            require(factory,"로컬 AU 팩토리 조회");
        }
        const auto component = installed ? AudioComponentFindNext(nullptr,&description)
            : AudioComponentRegister(&description, CFSTR("Visual Novel VocalChain: 독립 검증"), 0x00030000, factory);
        require(component != nullptr, "AU 조회");
        UInt32 version = 0;
        ok(AudioComponentGetVersion(component, &version), "설치된 AU 버전 조회");
        require(version == 0x00030000, "AU 3.0.0 확인");
        testFormats(component);
        testState(component);
        testAutomation(component);
        testLatency(component);
        testSweep(component);
        testEnsemble(component);
        testOutputSafety(component);
        testImpulseAndSpeed(component);
        std::puts(installed ? "설치본 AU 호스트 검증 통과" : "독립 AU 호스트 검증 통과");
    }
}
