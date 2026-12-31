#include "Contract.hpp"
#include "Mixer.hpp"
#include "OutputGuard.hpp"
#include <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstring>
#include <dlfcn.h>
#include <mutex>
#include <new>
#include <vector>

namespace {
using namespace waifu;

constexpr auto effectType = kAudioUnitType_Effect;
constexpr OSType effectSubtype = 'WfA1';
constexpr OSType manufacturer = 'Wafu';
constexpr AudioUnitParameterID messageSeconds = Seconds;
constexpr UInt32 parameterCount = Count;
constexpr auto parameterIDs=[] {
    std::array<AudioUnitParameterID,Count> a{};
    for(unsigned i=0;i<Count;++i) a[i]=i;
    return a;
}();
const auto defaults=[] {
    std::array<float,Count> a{};
    std::copy_n(initialState().value,Count,a.begin());
    return a;
}();
constexpr std::array<AUChannelInfo, 3> channels{{{1, 1}, {1, 2}, {2, 2}}};

struct ParameterRange {
    float minimum;
    float maximum;
    AudioUnitParameterUnit unit;
};

ParameterRange range(AudioUnitParameterID id) {
    id=baseParam(id);
    if (id==Mask) return {0,15,kAudioUnitParameterUnit_Indexed};
    if (id==DeessHz) return {3000,10000,kAudioUnitParameterUnit_Hertz};
    if (id==PitchKey) return {0,11,kAudioUnitParameterUnit_Indexed};
    if (id==PitchScale) return {0,2,kAudioUnitParameterUnit_Indexed};
    if (id==PitchSpeed) return {5,250,kAudioUnitParameterUnit_Milliseconds};
    if (id == Character) return {0, 3, kAudioUnitParameterUnit_Indexed};
    if (id == Language) return {0, 2, kAudioUnitParameterUnit_Indexed};
    if (id == Pin) return {0, 1, kAudioUnitParameterUnit_Boolean};
    if (id == Place) return {0, 6, kAudioUnitParameterUnit_Indexed};
    if (id == messageSeconds) return {1, 10, kAudioUnitParameterUnit_Seconds};
    return {0, 1, kAudioUnitParameterUnit_Generic};
}

float bounded(AudioUnitParameterID id, float value) {
    const auto limits = range(id);
    value = std::clamp(value, limits.minimum, limits.maximum);
    return (limits.unit==kAudioUnitParameterUnit_Indexed || limits.unit==kAudioUnitParameterUnit_Boolean) ? std::round(value) : value;
}

CFStringRef parameterName(AudioUnitParameterID id) {
    switch (id) {
        case Mask: return CFSTR("활성 캐릭터");
        case DeessHz: return CFSTR("De-esser · 주파수");
        case PitchKey: return CFSTR("Pitch Correction · 조성");
        case PitchScale: return CFSTR("Pitch Correction · 음계");
        case PitchSpeed: return CFSTR("Pitch Correction · 속도");
        case PitchAmount: return CFSTR("Pitch Correction · 강도");
        case Hug: return CFSTR("Compressor · 포옹");
        case Time: return CFSTR("EQ · 시간대");
        case Warmth: return CFSTR("Saturation · 홍조");
        case Place: return CFSTR("장소");
        case Pan: return CFSTR("Pan / ADT · 위치");
        case Stroke: return CFSTR("De-esser · 쓰다듬기");
        case Pin: return CFSTR("Pitch Correction · 머리핀");
        case Character: return CFSTR("캐릭터");
        case Language: return CFSTR("언어");
        case messageSeconds: return CFSTR("알림 표시 시간");
        default: return CFSTR("");
    }
}

CFArrayRef valueNames(UInt32 id) {
    if (id == Character) {
        const void* characters[] = {CFSTR("츤데레"), CFSTR("쿨데레"), CFSTR("얀데레"), CFSTR("메가데레")};
        return CFArrayCreate(nullptr, characters, 4, &kCFTypeArrayCallBacks);
    }
    if (id == Language) {
        const void* languages[] = {CFSTR("한국어"), CFSTR("日本語"), CFSTR("English")};
        return CFArrayCreate(nullptr, languages, 3, &kCFTypeArrayCallBacks);
    }
    const void* names[] = {CFSTR("교실"), CFSTR("체육관"), CFSTR("방"),
                           CFSTR("수영장"), CFSTR("해변"), CFSTR("성당"), CFSTR("육교")};
    return CFArrayCreate(kCFAllocatorDefault, names, std::size(names), &kCFTypeArrayCallBacks);
}

template<typename T>
OSStatus writeProperty(void* output, const T& value) {
    std::memcpy(output, &value, sizeof(T));
    return noErr;
}

template<typename T>
T readProperty(const void* input) {
    T value{};
    std::memcpy(&value, input, sizeof(T));
    return value;
}

OSStatus requireGlobal(AudioUnitScope scope, AudioUnitElement element) {
    if (scope != kAudioUnitScope_Global) return kAudioUnitErr_InvalidScope;
    return element == 0 ? noErr : kAudioUnitErr_InvalidElement;
}

bool busScope(AudioUnitScope scope) {
    return scope == kAudioUnitScope_Input || scope == kAudioUnitScope_Output;
}

bool supportedRate(double rate) {
    return std::isfinite(rate) && rate >= 8000 && rate <= 384000;
}

AudioStreamBasicDescription defaultFormat() {
    return {44100, kAudioFormatLinearPCM,
            kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            sizeof(float), 1, sizeof(float), 2, 32, 0};
}

bool interleaved(const AudioStreamBasicDescription& f) {
    return !(f.mFormatFlags & kAudioFormatFlagIsNonInterleaved);
}

bool supportedFormat(const AudioStreamBasicDescription& f) {
    constexpr auto flags = kAudioFormatFlagsNativeFloatPacked |
                           kAudioFormatFlagIsNonInterleaved | kAudioFormatFlagIsNonMixable;
    const UInt32 sampleStride = interleaved(f) ? f.mChannelsPerFrame : 1;
    return supportedRate(f.mSampleRate) && f.mFormatID == kAudioFormatLinearPCM &&
           (f.mFormatFlags & kAudioFormatFlagsNativeFloatPacked) == kAudioFormatFlagsNativeFloatPacked &&
           (f.mFormatFlags & ~flags) == 0 && f.mFramesPerPacket == 1 && f.mBitsPerChannel == 32 &&
           f.mChannelsPerFrame >= 1 && f.mChannelsPerFrame <= 2 &&
           f.mBytesPerFrame == sizeof(float) * sampleStride && f.mBytesPerPacket == f.mBytesPerFrame;
}

struct Parameter {
    std::atomic<uint64_t> current{0};

    static float value(uint64_t packed) {
        const auto bits = static_cast<uint32_t>(packed);
        float result;
        std::memcpy(&result, &bits, sizeof(result));
        return result;
    }

    static uint64_t next(uint64_t previous, float value) {
        uint32_t bits;
        std::memcpy(&bits, &value, sizeof(bits));
        const auto revision = (previous >> 32) + 1;
        return (revision << 32) | bits;
    }

    float load() const { return value(current.load()); }

    void set(float value) {
        auto previous = current.load();
        while (!current.compare_exchange_weak(previous, next(previous, value))) {}
    }

    void publish(uint64_t previous, float value) {
        current.compare_exchange_strong(previous, next(previous, value));
    }
};
static_assert(std::atomic<uint64_t>::is_always_lock_free);

template<typename Callback>
struct Listener {
    std::atomic<uint32_t> version{0};
    std::atomic<Callback> callback{nullptr};
    std::atomic<void*> context{nullptr};
    std::atomic<AudioUnitPropertyID> property{0};

    void set(Callback fn, void* data, AudioUnitPropertyID id = 0) {
        ++version;
        context = data;
        property = id;
        callback = fn;
        ++version;
    }

    template<typename Invoke>
    void visit(Invoke invoke) const {
        const auto snapshot = version.load();
        if (snapshot & 1) return;
        const auto fn = callback.load();
        auto* const data = context.load();
        const auto id = property.load();
        if (fn && snapshot == version.load()) invoke(fn, data, id);
    }
};

struct ScheduledEvent {
    AudioUnitParameterEvent event{};
    UInt32 order = 0;

    int64_t offset() const {
        if (event.eventType == kParameterEvent_Ramped) return event.eventValues.ramp.startBufferOffset;
        return event.eventValues.immediate.bufferOffset;
    }

    float valueAt(UInt32 frame) const {
        const auto id = event.parameter;
        if (event.eventType == kParameterEvent_Immediate)
            return bounded(id, event.eventValues.immediate.value);
        const auto& ramp = event.eventValues.ramp;
        const auto elapsed = int64_t(frame) - ramp.startBufferOffset;
        const float start = bounded(id, ramp.startValue);
        const float end = bounded(id, ramp.endValue);
        if (elapsed >= ramp.durationInFrames) return end;
        return start + (end - start) * (float(elapsed) / float(ramp.durationInFrames));
    }
};

struct BufferPair {
    UInt32 count = 0;
    AudioBuffer buffers[2]{};

    AudioBufferList* list() { return reinterpret_cast<AudioBufferList*>(this); }

    void setup(const AudioStreamBasicDescription& format, float* storage, UInt32 frames, UInt32 stride) {
        count = interleaved(format) ? 1 : format.mChannelsPerFrame;
        const UInt32 channels = interleaved(format) ? format.mChannelsPerFrame : 1;
        for (UInt32 index = 0; index < count; ++index)
            buffers[index] = {channels, frames * format.mBytesPerFrame, storage + stride * index};
    }
};
static_assert(offsetof(BufferPair, buffers) == offsetof(AudioBufferList, mBuffers));

class Unit {
public:
    AudioUnit instance = nullptr;
    AudioStreamBasicDescription input = defaultFormat();
    AudioStreamBasicDescription output = defaultFormat();
    AudioUnitConnection connection{};
    AURenderCallbackStruct callback{};
    std::array<Parameter, parameterCount> parameters{};
    std::atomic<bool> bypass{false};
    std::atomic<OSStatus> lastRenderError{noErr};
    UInt32 maxFrames = 4096;
    bool initialized = false;
    UInt32 offline = 0;
    UInt32 allocateInput = 1;
    UInt32 allocateOutput = 1;
    std::vector<float> inputStorage;
    std::vector<float> outputStorage;
    Mixer mixer;
    State snapshot() const {
        State s;
        for(unsigned i=0;i<Count;++i) s.value[i]=parameters[i].load();
        focus(s);
        return s;
    }
    void change(unsigned id,float value) {
        const State before=snapshot();
        State s=before;
        writeControl(s,id,bounded(id,value));
        focus(s);
        for(unsigned i=0;i<Count;++i)
            if(s.value[i]!=before.value[i] || i==id) parameters[i].set(s.value[i]);
    }
    OutputGuard outputGuard;
    std::array<ScheduledEvent, 1024> events{};
    UInt32 eventCount = 0;
    struct ActiveRamp {
        ScheduledEvent event{};
        uint64_t elapsed = 0;
        uint64_t expected = 0;
        bool active = false;
    };
    std::array<ActiveRamp, parameterCount> ramps{};

    Unit() {
        for (UInt32 id = 0; id < parameterCount; ++id) parameters[id].set(defaults[id]);
    }

    ~Unit() { CFRelease(preset.presetName); }

    AUPreset copyPreset() const {
        const std::lock_guard guard(presetControl);
        CFRetain(preset.presetName);
        return preset;
    }

    OSStatus setPreset(SInt32 number, CFStringRef name) {
        if (number >= 0 || !name || CFGetTypeID(name) != CFStringGetTypeID())
            return kAudioUnitErr_InvalidPropertyValue;
        const auto copy = CFStringCreateCopy(kCFAllocatorDefault, name);
        if (!copy) return memFullErr;
        const std::lock_guard guard(presetControl);
        CFRelease(preset.presetName);
        preset = {number, copy};
        return noErr;
    }

    OSStatus initialize() {
        if (initialized) return noErr;
        const auto supported = std::find_if(channels.begin(), channels.end(), [&](const auto& pair) {
            return input.mChannelsPerFrame == static_cast<UInt32>(pair.inChannels) &&
                   output.mChannelsPerFrame == static_cast<UInt32>(pair.outChannels);
        });
        if (supported == channels.end() || input.mSampleRate != output.mSampleRate)
            return kAudioUnitErr_FormatNotSupported;
        try {
            inputStorage.resize(maxFrames * input.mChannelsPerFrame);
            outputStorage.resize(maxFrames * output.mChannelsPerFrame);
            mixer.prepare(output.mSampleRate);
            resetDSP();
        } catch (const std::bad_alloc&) {
            return memFullErr;
        }
        initialized = true;
        return noErr;
    }

    void resetDSP() {
        mixer.reset(output.mSampleRate);
        outputGuard.prepare(output.mSampleRate);
        eventCount = 0;
        ramps = {};
        lastRenderError = noErr;
    }

    void notify(AudioUnitPropertyID id, AudioUnitScope scope, AudioUnitElement element) {
        for (const auto& listener : propertyListeners)
            listener.visit([&](auto fn, void* context, AudioUnitPropertyID property) {
                if (property == id) fn(context, instance, id, scope, element);
            });
    }

    OSStatus addProperty(AudioUnitPropertyID id, AudioUnitPropertyListenerProc fn, void* context) {
        return addListener(propertyListeners, fn, context, id);
    }

    OSStatus removeProperty(AudioUnitPropertyID id, AudioUnitPropertyListenerProc fn,
                            void* context, bool matchContext) {
        return removeListener(propertyListeners, fn, context, id, matchContext);
    }

    OSStatus addRender(AURenderCallback fn, void* context) {
        return addListener(renderListeners, fn, context, 0);
    }

    OSStatus removeRender(AURenderCallback fn, void* context) {
        return removeListener(renderListeners, fn, context, 0, true);
    }

    OSStatus render(AudioUnitRenderActionFlags& flags, const AudioTimeStamp* stamp,
                    UInt32 bus, UInt32 frames, AudioBufferList* data);

    AudioStreamBasicDescription& format(AudioUnitScope scope) {
        return scope == kAudioUnitScope_Input ? input : output;
    }

    const AudioStreamBasicDescription& format(AudioUnitScope scope) const {
        return scope == kAudioUnitScope_Input ? input : output;
    }

    OSStatus setFormat(AudioUnitScope scope, const AudioStreamBasicDescription& next) {
        auto& previous = format(scope);
        if (!supportedFormat(next)) return kAudioUnitErr_FormatNotSupported;
        if (std::memcmp(&next, &previous, sizeof(next)) == 0) return noErr;
        if (initialized) return kAudioUnitErr_Initialized;
        const bool rateChanged = previous.mSampleRate != next.mSampleRate;
        previous = next;
        notify(kAudioUnitProperty_StreamFormat, scope, 0);
        if (rateChanged) {
            notify(kAudioUnitProperty_SampleRate, scope, 0);
            if (scope == kAudioUnitScope_Output) notify(kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0);
        }
        return noErr;
    }

private:
    mutable std::mutex presetControl;
    AUPreset preset{-1, CFSTR("Visual Novel VocalChain")};
    std::mutex listenerControl;
    std::array<Listener<AudioUnitPropertyListenerProc>, 64> propertyListeners{};
    std::array<Listener<AURenderCallback>, 16> renderListeners{};

    template<typename Fn, size_t Size>
    OSStatus addListener(std::array<Listener<Fn>, Size>& listeners,
                         Fn fn, void* context, AudioUnitPropertyID property) {
        if (!fn) return paramErr;
        const std::lock_guard guard(listenerControl);
        auto* entry = static_cast<Listener<Fn>*>(nullptr);
        for (auto& listener : listeners) {
            if (listener.callback == fn && listener.context == context && listener.property == property)
                return noErr;
            if (!entry && !listener.callback) entry = &listener;
        }
        if (!entry) return memFullErr;
        entry->set(fn, context, property);
        return noErr;
    }

    template<typename Fn, size_t Size>
    OSStatus removeListener(std::array<Listener<Fn>, Size>& listeners, Fn fn,
                            void* context, AudioUnitPropertyID property, bool matchContext) {
        const std::lock_guard guard(listenerControl);
        for (auto& listener : listeners)
            if (listener.callback == fn && listener.property == property &&
                (!matchContext || listener.context == context)) listener.set(nullptr, nullptr);
        return noErr;
    }

    void renderNotifications(AudioUnitRenderActionFlags flags, const AudioTimeStamp* stamp,
                             UInt32 bus, UInt32 frames, AudioBufferList* data) {
        for (const auto& listener : renderListeners)
            listener.visit([&](auto fn, void* context, AudioUnitPropertyID) {
                auto callbackFlags = flags;
                fn(context, &callbackFlags, stamp, bus, frames, data);
            });
    }

    OSStatus renderFrames(AudioUnitRenderActionFlags& flags, const AudioTimeStamp* stamp,
                          UInt32 frames, AudioBufferList* data);
};

bool usableBuffers(const AudioBufferList& buffers, const AudioStreamBasicDescription& format, UInt32 frames) {
    const UInt32 count = interleaved(format) ? 1 : format.mChannelsPerFrame;
    if (buffers.mNumberBuffers != count) return false;
    const UInt32 channels = interleaved(format) ? format.mChannelsPerFrame : 1;
    for (UInt32 index = 0; index < count; ++index) {
        const auto& buffer = buffers.mBuffers[index];
        if (!buffer.mData || buffer.mNumberChannels != channels ||
            buffer.mDataByteSize < frames * format.mBytesPerFrame) return false;
    }
    return true;
}

float sample(const AudioBufferList& buffers, const AudioStreamBasicDescription& format,
             UInt32 channel, UInt32 frame) {
    if (interleaved(format))
        return static_cast<const float*>(buffers.mBuffers[0].mData)[frame * format.mChannelsPerFrame + channel];
    return static_cast<const float*>(buffers.mBuffers[channel].mData)[frame];
}

void setSample(AudioBufferList& buffers, const AudioStreamBasicDescription& format,
               UInt32 channel, UInt32 frame, float value) {
    if (interleaved(format))
        static_cast<float*>(buffers.mBuffers[0].mData)[frame * format.mChannelsPerFrame + channel] = value;
    else
        static_cast<float*>(buffers.mBuffers[channel].mData)[frame] = value;
}

float finiteSignal(float x) {
    return std::isfinite(x) ? x : 0.0f;
}

OSStatus Unit::renderFrames(AudioUnitRenderActionFlags& flags, const AudioTimeStamp* stamp,
                            UInt32 frames, AudioBufferList* data) {
    if (frames == 0) return noErr;

    BufferPair internalOutput;
    internalOutput.setup(output, outputStorage.data(), frames, maxFrames);
    if (data->mNumberBuffers != internalOutput.count) return kAudioUnitErr_FormatNotSupported;
    for (UInt32 index = 0; index < internalOutput.count; ++index) {
        auto& target = data->mBuffers[index];
        if (!target.mData && allocateOutput) target = internalOutput.buffers[index];
    }
    if (!usableBuffers(*data, output, frames)) return kAudioUnitErr_FormatNotSupported;

    BufferPair source;
    source.setup(input, inputStorage.data(), frames, maxFrames);
    if (!allocateInput) {
        for (UInt32 index = 0; index < source.count; ++index) source.buffers[index].mData = nullptr;
    }
    auto inputFlags = flags & ~(kAudioUnitRenderAction_PreRender | kAudioUnitRenderAction_PostRender |
                                kAudioUnitRenderAction_OutputIsSilence | kAudioUnitRenderAction_PostRenderError);
    OSStatus status = noErr;
    if (connection.sourceAudioUnit)
        status = AudioUnitRender(connection.sourceAudioUnit, &inputFlags, stamp,
                                 connection.sourceOutputNumber, frames, source.list());
    else if (callback.inputProc)
        status = callback.inputProc(callback.inputProcRefCon, &inputFlags, stamp, 0, frames, source.list());
    else
        return kAudioUnitErr_NoConnection;
    if (status != noErr) return status;

    const bool silentInput = (inputFlags & kAudioUnitRenderAction_OutputIsSilence) != 0;
    if (!silentInput && !usableBuffers(*source.list(), input, frames)) return kAudioUnitErr_FormatNotSupported;
    const bool dry = bypass.load();
    const bool monoIn = input.mChannelsPerFrame == 1;
    const bool monoOut = output.mChannelsPerFrame == 1;
    bool silentOutput = true;

    std::array<uint64_t, parameterCount> revisions{};
    State state{};
    for (UInt32 id = 0; id < parameterCount; ++id) {
        revisions[id] = parameters[id].current.load();
        state.value[id] = Parameter::value(revisions[id]);
        if (ramps[id].active && ramps[id].expected != revisions[id]) ramps[id].active = false;
    }

    arrange(state,false);
    std::sort(events.begin(), events.begin() + eventCount, [](const auto& lhs, const auto& rhs) {
        if (lhs.offset() == rhs.offset()) return lhs.order < rhs.order;
        return lhs.offset() < rhs.offset();
    });

    UInt32 nextEvent = 0;
    bool changed = false;
    for (UInt32 frame = 0; frame < frames; ++frame) {
        while (nextEvent < eventCount && events[nextEvent].offset() <= frame) {
            const auto& event = events[nextEvent++];
            auto& ramp = ramps[event.event.parameter];
            ramp.event = event;
            ramp.elapsed = uint64_t(int64_t(frame) - event.offset());
            ramp.active = true;
        }
        // Membership and focus must be established before focused controls at
        // the same sample, irrespective of their numeric parameter IDs.
        auto applyEvent = [&](UInt32 id) {
            auto& ramp = ramps[id];
            if (!ramp.active) return;
            const auto& event = ramp.event.event;
            float value;
            if (event.eventType == kParameterEvent_Immediate) {
                value = event.eventValues.immediate.value;
                ramp.active = false;
            } else {
                const auto& r = event.eventValues.ramp;
                const float fraction = r.durationInFrames == 0 ? 1.f :
                    std::min(1.f, float(double(ramp.elapsed) / r.durationInFrames));
                value = bounded(id, r.startValue) + (bounded(id, r.endValue) - bounded(id, r.startValue)) * fraction;
                if (ramp.elapsed >= r.durationInFrames) ramp.active = false;
                else ++ramp.elapsed;
                if(baseParam(id)==Pan && voiceCount(state)>1 && ramp.elapsed>1) {
                    const int c=id>=Bank ? (id-Bank)/10 : int(state.value[Character]);
                    const float x=state.value[slot(c,Pan)];
                    // A discrete order swap can put us ahead of a continuous
                    // ramp. Wait for the requested position to catch up.
                    if((r.endValue-r.startValue)*(value-x)<0) return;
                }
            }
            writeControl(state,id,bounded(id,value));
            changed = true;
        };
        applyEvent(Mask);
        applyEvent(Character);
        for (UInt32 id=0; id<parameterCount; ++id)
            if (id != Mask && id != Character) applyEvent(id);

        const float dryLeft = silentInput ? 0 : finiteSignal(sample(*source.list(), input, 0, frame));
        const float dryRight = silentInput || monoIn
            ? dryLeft : finiteSignal(sample(*source.list(), input, 1, frame));
        float left = dryLeft;
        float right = dryRight;
        mixer.process(left,right,state,monoOut,dry);
        if (monoOut) left = 0.5f * left + 0.5f * right;
        if (!dry && (state.value[Mask]!=0 || mixer.clean<1)) outputGuard.process(left, right, monoOut);
        left = finiteSignal(left);
        right = finiteSignal(right);
        setSample(*data, output, 0, frame, left);
        if (!monoOut) setSample(*data, output, 1, frame, right);
        silentOutput = silentOutput && left == 0 && (monoOut || right == 0);
    }

    if(changed) {
        focus(state);
        for(unsigned id=0;id<Count;++id) {
            if(state.value[id]!=Parameter::value(revisions[id])) {
                parameters[id].publish(revisions[id],state.value[id]);
                if (ramps[id].active) ramps[id].expected = Parameter::next(revisions[id],state.value[id]);
            } else if (ramps[id].active) ramps[id].expected = revisions[id];
        }
    }
    for (UInt32 index = 0; index < data->mNumberBuffers; ++index)
        data->mBuffers[index].mDataByteSize = frames * output.mBytesPerFrame;
    if (silentOutput) flags |= kAudioUnitRenderAction_OutputIsSilence;
    else flags &= ~kAudioUnitRenderAction_OutputIsSilence;
    return noErr;
}

OSStatus Unit::render(AudioUnitRenderActionFlags& flags, const AudioTimeStamp* stamp,
                      UInt32 bus, UInt32 frames, AudioBufferList* data) {
    if (!initialized) return kAudioUnitErr_Uninitialized;
    if (bus != 0) return kAudioUnitErr_InvalidElement;
    if (frames > maxFrames) return kAudioUnitErr_TooManyFramesToProcess;
    if (!stamp || !data) return paramErr;
    renderNotifications(flags | kAudioUnitRenderAction_PreRender, stamp, bus, frames, data);
    const auto status = renderFrames(flags, stamp, frames, data);
    eventCount = 0;
    if (status != noErr) {
        lastRenderError = status;
        notify(kAudioUnitProperty_LastRenderError, kAudioUnitScope_Global, 0);
    }
    const auto errorFlag = status == noErr ? 0 : kAudioUnitRenderAction_PostRenderError;
    renderNotifications(flags | kAudioUnitRenderAction_PostRender | errorFlag, stamp, bus, frames, data);
    return status;
}

CFDictionaryRef saveState(const Unit& unit) {
    auto* dict = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks,
                                           &kCFTypeDictionaryValueCallBacks);
    const auto insertNumber = [&](CFStringRef key, SInt32 value) {
        const auto number = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &value);
        CFDictionarySetValue(dict, key, number);
        CFRelease(number);
    };
    // AU preset version 0 identifies the standard AU preset envelope.
    insertNumber(CFSTR(kAUPresetVersionKey), 0);
    insertNumber(CFSTR(kAUPresetTypeKey), effectType);
    insertNumber(CFSTR(kAUPresetSubtypeKey), effectSubtype);
    insertNumber(CFSTR(kAUPresetManufacturerKey), manufacturer);
    const auto preset = unit.copyPreset();
    insertNumber(CFSTR(kAUPresetNumberKey), preset.presetNumber);
    CFDictionarySetValue(dict, CFSTR(kAUPresetNameKey), preset.presetName);
    CFRelease(preset.presetName);

    std::array<UInt32, parameterCount + 2> words{};
    words[0] = CFSwapInt32HostToBig(3);
    const auto saved=unit.snapshot();
    for (UInt32 id = 0; id < parameterCount; ++id) {
        const auto value = saved.value[id];
        UInt32 bits;
        std::memcpy(&bits, &value, sizeof(bits));
        words[id + 1] = CFSwapInt32HostToBig(bits);
    }
    words.back() = CFSwapInt32HostToBig(unit.bypass ? 1 : 0);
    auto* data = CFDataCreate(kCFAllocatorDefault, reinterpret_cast<const UInt8*>(words.data()),
                              sizeof(words));
    CFDictionarySetValue(dict, CFSTR(kAUPresetDataKey), data);
    CFRelease(data);
    return dict;
}

OSStatus restoreState(Unit& unit, CFDictionaryRef dict) {
    if (!dict || CFGetTypeID(dict) != CFDictionaryGetTypeID()) return kAudioUnitErr_InvalidPropertyValue;
    const auto matches = [&](CFStringRef key, SInt32 expected) {
        const auto object = CFDictionaryGetValue(dict, key);
        SInt32 value = 0;
        return object && CFGetTypeID(object) == CFNumberGetTypeID() &&
               CFNumberGetValue(static_cast<CFNumberRef>(object), kCFNumberSInt32Type, &value) &&
               value == expected;
    };
    if (!matches(CFSTR(kAUPresetVersionKey), 0) || !matches(CFSTR(kAUPresetTypeKey), effectType) ||
        !matches(CFSTR(kAUPresetSubtypeKey), effectSubtype) ||
        !matches(CFSTR(kAUPresetManufacturerKey), manufacturer)) return kAudioUnitErr_InvalidPropertyValue;
    const auto object = CFDictionaryGetValue(dict, CFSTR(kAUPresetDataKey));
    if (!object || CFGetTypeID(object) != CFDataGetTypeID()) return kAudioUnitErr_InvalidPropertyValue;
    const auto data = static_cast<CFDataRef>(object);
    std::array<UInt32, parameterCount + 2> words{};
    const auto length = CFDataGetLength(data);
    const bool legacy = length == 8 * sizeof(UInt32);
    const bool v2=length==12*sizeof(UInt32);
    if (!legacy && !v2 && length != sizeof(words)) return kAudioUnitErr_InvalidPropertyValue;
    CFDataGetBytes(data, CFRangeMake(0, length), reinterpret_cast<UInt8*>(words.data()));
    if (CFSwapInt32BigToHost(words[0]) != (legacy ? 1 : v2 ? 2 : 3)) return kAudioUnitErr_InvalidPropertyValue;
    auto values = defaults;
    const UInt32 storedCount = legacy ? 6 : v2 ? 10 : parameterCount;
    for (UInt32 id = 0; id < storedCount; ++id) {
        const UInt32 bits = CFSwapInt32BigToHost(words[id + 1]);
        std::memcpy(&values[id], &bits, sizeof(bits));
        if (!std::isfinite(values[id])) return kAudioUnitErr_InvalidPropertyValue;
    }
    if (legacy) {
        // Preserve old brightness at midnight, sunset and noon.
        const double brightness = 2 * std::clamp(double(values[Time]), 0., 1.) - 1;
        const double hour = 12 + 12 * std::acos(brightness) / 3.141592653589793;
        values[Time] = hour > 23.5 ? 0 : float(std::min(hour, 23.) / 23);
    }
    const auto name = CFDictionaryGetValue(dict, CFSTR(kAUPresetNameKey));
    const auto numberObject = CFDictionaryGetValue(dict, CFSTR(kAUPresetNumberKey));
    SInt32 number = -1;
    if (numberObject && (CFGetTypeID(numberObject) != CFNumberGetTypeID() ||
        !CFNumberGetValue(static_cast<CFNumberRef>(numberObject), kCFNumberSInt32Type, &number)))
        return kAudioUnitErr_InvalidPropertyValue;
    if (name) {
        const auto status = unit.setPreset(number, static_cast<CFStringRef>(name));
        if (status != noErr) return status;
    }

    State s;
    for(unsigned id=0;id<Count;++id) s.value[id]=bounded(id,values[id]);
    if(legacy || v2) {
        int c=int(s.value[Character]);
        s.value[Mask]=1<<c;
        constexpr float oldSpeed[]={38,62,14,25};
        if(v2) s.value[PitchSpeed]=oldSpeed[c];
        for(auto id:localParams) s.value[slot(c,id)]=s.value[id];
    }
    arrange(s,false); focus(s);
    for(unsigned id=0;id<Count;++id) unit.parameters[id].set(s.value[id]);
    unit.bypass = CFSwapInt32BigToHost(words[storedCount+1]) != 0;
    unit.notify(kAudioUnitProperty_BypassEffect, kAudioUnitScope_Global, 0);
    if (name) unit.notify(kAudioUnitProperty_PresentPreset, kAudioUnitScope_Global, 0);
    AudioUnitParameter changed{unit.instance, kAUParameterListener_AnyParameter, kAudioUnitScope_Global, 0};
    AUParameterListenerNotify(nullptr, nullptr, &changed);
    return noErr;
}

struct PropertyInfo {
    UInt32 size = 0;
    bool writable = false;
    bool readable = true;
};

OSStatus propertyInfo(AudioUnitPropertyID id, AudioUnitScope scope, AudioUnitElement element,
                      PropertyInfo& info) {
    switch (id) {
        case kAudioUnitProperty_StreamFormat:
        case kAudioUnitProperty_SampleRate:
        case kAudioUnitProperty_ShouldAllocateBuffer:
            if (!busScope(scope)) return kAudioUnitErr_InvalidScope;
            if (element != 0) return kAudioUnitErr_InvalidElement;
            if (id == kAudioUnitProperty_StreamFormat) info = {sizeof(AudioStreamBasicDescription), true};
            else if (id == kAudioUnitProperty_SampleRate) info = {sizeof(Float64), true};
            else info = {sizeof(UInt32), true};
            return noErr;
        case kAudioUnitProperty_MakeConnection:
        case kAudioUnitProperty_SetRenderCallback:
            if (scope != kAudioUnitScope_Input) return kAudioUnitErr_InvalidScope;
            if (element != 0) return kAudioUnitErr_InvalidElement;
            if (id == kAudioUnitProperty_MakeConnection) info = {sizeof(AudioUnitConnection), true, false};
            else info = {sizeof(AURenderCallbackStruct), true, false};
            return noErr;
        case kAudioUnitProperty_ElementCount:
        case kAudioUnitProperty_ParameterList:
            if (!busScope(scope) && scope != kAudioUnitScope_Global) return kAudioUnitErr_InvalidScope;
            if (element != 0) return kAudioUnitErr_InvalidElement;
            info.size = id == kAudioUnitProperty_ElementCount ? sizeof(UInt32) :
                scope == kAudioUnitScope_Global ? sizeof(parameterIDs) : 0;
            return noErr;
        case kAudioUnitProperty_ParameterInfo:
        case kAudioUnitProperty_ParameterValueStrings:
            if (scope != kAudioUnitScope_Global) return kAudioUnitErr_InvalidScope;
            if (element >= parameterCount) return kAudioUnitErr_InvalidParameter;
            if (id == kAudioUnitProperty_ParameterInfo) info.size = sizeof(AudioUnitParameterInfo);
            else if (element == Place || element == Character || element == Language) info.size = sizeof(CFArrayRef);
            else return kAudioUnitErr_InvalidProperty;
            return noErr;
        default:
            break;
    }
    if (const auto status = requireGlobal(scope, element); status != noErr) return status;
    switch (id) {
        case kAudioUnitProperty_MaximumFramesPerSlice:
        case kAudioUnitProperty_BypassEffect:
        case kAudioUnitProperty_OfflineRender:
            info = {sizeof(UInt32), true};
            break;
        case kAudioUnitProperty_ClassInfo:
        case kAudioUnitProperty_ClassInfoFromDocument:
            info = {sizeof(CFDictionaryRef), true};
            break;
        case kAudioUnitProperty_PresentPreset:
            info = {sizeof(AUPreset), true};
            break;
        case kAudioUnitProperty_SupportedNumChannels:
            info.size = sizeof(channels);
            break;
        case kAudioUnitProperty_LastRenderError:
            info.size = sizeof(OSStatus);
            break;
        case kAudioUnitProperty_Latency:
        case kAudioUnitProperty_TailTime:
            info.size = sizeof(Float64);
            break;
        case kAudioUnitProperty_CocoaUI:
            info.size = sizeof(AudioUnitCocoaViewInfo);
            break;
        default:
            return kAudioUnitErr_InvalidProperty;
    }
    return noErr;
}

OSStatus cocoaInfo(void* result) {
    // Locate the installed component from this binary even if its bundle is not yet registered.
    Dl_info location{};
    if (!dladdr(reinterpret_cast<const void*>(&cocoaInfo), &location) || !location.dli_fname)
        return kAudioUnitErr_InvalidProperty;
    @autoreleasepool {
        NSURL* executable = [NSURL fileURLWithFileSystemRepresentation:location.dli_fname
                                                           isDirectory:NO relativeToURL:nil];
        NSURL* bundle = executable.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent
            .URLByDeletingLastPathComponent;
        const AudioUnitCocoaViewInfo info{
            static_cast<CFURLRef>(CFRetain((__bridge CFURLRef)bundle)),
            {static_cast<CFStringRef>(CFRetain(CFSTR("WAViewFactory")))}
        };
        return writeProperty(result, info);
    }
}

bool canRamp(AudioUnitParameterID id) {
    id=baseParam(id);
    return id==DeessHz || id==PitchSpeed || id==PitchAmount || id==Hug || id==Time || id==Warmth || id==Pan || id==Stroke;
}

AudioUnitParameterInfo parameterInfo(AudioUnitParameterID id) {
    AudioUnitParameterInfo info{};
    const auto limits = range(id);
    info.cfNameString = id<Bank ? parameterName(id) :
        CFStringCreateWithFormat(nullptr,nullptr,CFSTR("%u · %@"),1+(id-Bank)/10,parameterName(baseParam(id)));
    // Generic views on older hosts still consult the legacy UTF-8 name.
    CFStringGetCString(info.cfNameString, info.name, sizeof(info.name), kCFStringEncodingUTF8);
    info.unit = limits.unit;
    info.minValue = limits.minimum;
    info.maxValue = limits.maximum;
    info.defaultValue = defaults[id];
    info.flags = kAudioUnitParameterFlag_IsReadable | kAudioUnitParameterFlag_IsWritable |
                 kAudioUnitParameterFlag_HasCFNameString;
    if(id>=Bank) info.flags |= kAudioUnitParameterFlag_CFNameRelease;
    id=baseParam(id);
    if (canRamp(id)) info.flags |= kAudioUnitParameterFlag_CanRamp;
    if (id == messageSeconds || id == Language) info.flags |= kAudioUnitParameterFlag_NonRealTime;
    return info;
}

struct Plugin {
    AudioComponentPlugInInterface interface;
    Unit* unit = nullptr;
};

Unit& unitOf(void* self) { return *static_cast<Plugin*>(self)->unit; }

OSStatus getPropertyInfo(void*, AudioUnitPropertyID id, AudioUnitScope scope, AudioUnitElement element,
                         UInt32* size, Boolean* writable) {
    PropertyInfo info;
    const auto status = propertyInfo(id, scope, element, info);
    if (status == noErr) {
        if (size) *size = info.size;
        if (writable) *writable = info.writable;
    }
    return status;
}

OSStatus getProperty(void* self, AudioUnitPropertyID id, AudioUnitScope scope, AudioUnitElement element,
                     void* result, UInt32* size) {
    if (!size) return paramErr;
    PropertyInfo info;
    if (const auto status = propertyInfo(id, scope, element, info); status != noErr) return status;
    if (!info.readable) return kAudioUnitErr_InvalidProperty;
    const auto available = *size;
    *size = info.size;
    if (available < info.size) return kAudioUnitErr_InvalidPropertyValue;
    if (info.size == 0) return noErr;
    if (!result) return paramErr;
    const auto& unit = unitOf(self);
    switch (id) {
        case kAudioUnitProperty_StreamFormat:
            return writeProperty(result, unit.format(scope));
        case kAudioUnitProperty_SampleRate:
            return writeProperty(result, unit.format(scope).mSampleRate);
        case kAudioUnitProperty_ShouldAllocateBuffer:
            return writeProperty(result, scope == kAudioUnitScope_Input ? unit.allocateInput : unit.allocateOutput);
        case kAudioUnitProperty_ElementCount:
            return writeProperty(result, UInt32(1));
        case kAudioUnitProperty_ParameterList:
            return writeProperty(result, parameterIDs);
        case kAudioUnitProperty_ParameterInfo:
            return writeProperty(result, parameterInfo(element));
        case kAudioUnitProperty_ParameterValueStrings:
            return writeProperty(result, valueNames(element));
        case kAudioUnitProperty_PresentPreset:
            return writeProperty(result, unit.copyPreset());
        case kAudioUnitProperty_SupportedNumChannels:
            return writeProperty(result, channels);
        case kAudioUnitProperty_MaximumFramesPerSlice:
            return writeProperty(result, unit.maxFrames);
        case kAudioUnitProperty_BypassEffect:
            return writeProperty(result, UInt32(unit.bypass));
        case kAudioUnitProperty_OfflineRender:
            return writeProperty(result, unit.offline);
        case kAudioUnitProperty_LastRenderError:
            return writeProperty(result, unit.lastRenderError.load());
        case kAudioUnitProperty_Latency:
            return writeProperty(result, Mixer::latency(unit.output.mSampleRate));
        case kAudioUnitProperty_TailTime: {
            double tail = 0;
            for (int profile = 0; profile < 28; ++profile) {
                const auto space = spaceFor(profile % 7, profile / 7);
                const auto repeats = std::ceil(std::log(0.0001) / std::log(std::clamp(space.feedback, 0.001, 0.98)));
                tail = std::max(tail, space.decay + 0.001 * space.delayMs * repeats);
            }
            return writeProperty(result, tail);
        }
        case kAudioUnitProperty_ClassInfo:
        case kAudioUnitProperty_ClassInfoFromDocument:
            return writeProperty(result, saveState(unit));
        case kAudioUnitProperty_CocoaUI:
            return cocoaInfo(result);
        default:
            return kAudioUnitErr_InvalidProperty;
    }
}

OSStatus setProperty(void* self, AudioUnitPropertyID id, AudioUnitScope scope, AudioUnitElement element,
                     const void* data, UInt32 size) {
    PropertyInfo info;
    if (const auto status = propertyInfo(id, scope, element, info); status != noErr) return status;
    if (!info.writable) return kAudioUnitErr_PropertyNotWritable;
    if (!data || size != info.size) return kAudioUnitErr_InvalidPropertyValue;
    auto& unit = unitOf(self);
    switch (id) {
        case kAudioUnitProperty_StreamFormat:
            return unit.setFormat(scope, readProperty<AudioStreamBasicDescription>(data));
        case kAudioUnitProperty_SampleRate: {
            auto format = unit.format(scope);
            format.mSampleRate = readProperty<Float64>(data);
            return unit.setFormat(scope, format);
        }
        case kAudioUnitProperty_MaximumFramesPerSlice: {
            const auto value = readProperty<UInt32>(data);
            if (value == 0 || value > 1'048'576) return kAudioUnitErr_InvalidPropertyValue;
            if (unit.initialized && value != unit.maxFrames) return kAudioUnitErr_Initialized;
            unit.maxFrames = value;
            break;
        }
        case kAudioUnitProperty_ShouldAllocateBuffer: {
            if (unit.initialized) return kAudioUnitErr_Initialized;
            auto& allocate = scope == kAudioUnitScope_Input ? unit.allocateInput : unit.allocateOutput;
            allocate = readProperty<UInt32>(data) != 0;
            break;
        }
        case kAudioUnitProperty_BypassEffect:
            unit.bypass = readProperty<UInt32>(data) != 0;
                    break;
        case kAudioUnitProperty_OfflineRender:
            unit.offline = readProperty<UInt32>(data) != 0;
            break;
        case kAudioUnitProperty_PresentPreset: {
            const auto preset = readProperty<AUPreset>(data);
            const auto status = unit.setPreset(preset.presetNumber, preset.presetName);
            if (status != noErr) return status;
            break;
        }
        case kAudioUnitProperty_ClassInfo:
        case kAudioUnitProperty_ClassInfoFromDocument: {
            const auto status = restoreState(unit, readProperty<CFDictionaryRef>(data));
            if (status != noErr) return status;
            break;
        }
        case kAudioUnitProperty_SetRenderCallback:
            unit.callback = readProperty<AURenderCallbackStruct>(data);
            unit.connection = {};
            break;
        case kAudioUnitProperty_MakeConnection: {
            const auto connection = readProperty<AudioUnitConnection>(data);
            if (connection.destInputNumber != element) return kAudioUnitErr_InvalidElement;
            if (connection.sourceAudioUnit == unit.instance) return kAudioUnitErr_InvalidPropertyValue;
            if (connection.sourceAudioUnit) {
                AudioStreamBasicDescription format{};
                UInt32 formatSize = sizeof(format);
                const auto getStatus = AudioUnitGetProperty(connection.sourceAudioUnit, kAudioUnitProperty_StreamFormat,
                    kAudioUnitScope_Output, connection.sourceOutputNumber, &format, &formatSize);
                if (getStatus != noErr) return getStatus;
                const auto setStatus = unit.setFormat(scope, format);
                if (setStatus != noErr) return setStatus;
            }
            unit.connection = connection;
            unit.callback = {};
            break;
        }
        default:
            return kAudioUnitErr_InvalidProperty;
    }
    unit.notify(id, scope, element);
    return noErr;
}

OSStatus getParameter(void* self, AudioUnitParameterID id, AudioUnitScope scope, AudioUnitElement element,
                      AudioUnitParameterValue* value) {
    if (const auto status = requireGlobal(scope, element); status != noErr) return status;
    if (id >= parameterCount) return kAudioUnitErr_InvalidParameter;
    if (!value) return paramErr;
    *value = unitOf(self).parameters[id].load();
    return noErr;
}

OSStatus scheduleParameters(void* self, const AudioUnitParameterEvent* events, UInt32 count) {
    if (!events && count) return paramErr;
    auto& unit = unitOf(self);
    if (count > unit.events.size() - unit.eventCount) return memFullErr;
    for (UInt32 index = 0; index < count; ++index) {
        const auto& event = events[index];
        if (const auto status = requireGlobal(event.scope, event.element); status != noErr) return status;
        if (event.parameter >= parameterCount) return kAudioUnitErr_InvalidParameter;
        if (event.eventType == kParameterEvent_Immediate) {
            if (!std::isfinite(event.eventValues.immediate.value)) return kAudioUnitErr_InvalidParameterValue;
        } else if (event.eventType == kParameterEvent_Ramped) {
            if (!canRamp(event.parameter) ||
                !std::isfinite(event.eventValues.ramp.startValue) ||
                !std::isfinite(event.eventValues.ramp.endValue)) return kAudioUnitErr_InvalidParameterValue;
        } else {
            return kAudioUnitErr_InvalidParameterValue;
        }
    }
    // AUv2 schedules these events from pre-render notification on the render thread.
    for (UInt32 index = 0; index < count; ++index) {
        unit.events[unit.eventCount] = {events[index], unit.eventCount};
        ++unit.eventCount;
    }
    return noErr;
}

OSStatus setParameter(void* self, AudioUnitParameterID id, AudioUnitScope scope, AudioUnitElement element,
                      AudioUnitParameterValue value, UInt32 offset) {
    if (const auto status = requireGlobal(scope, element); status != noErr) return status;
    if (id >= parameterCount) return kAudioUnitErr_InvalidParameter;
    if (!std::isfinite(value)) return kAudioUnitErr_InvalidParameterValue;
    if (offset) {
        AudioUnitParameterEvent event{};
        event.scope = scope;
        event.element = element;
        event.parameter = id;
        event.eventType = kParameterEvent_Immediate;
        event.eventValues.immediate = {offset, value};
        return scheduleParameters(self, &event, 1);
    }
    auto& unit = unitOf(self);
    unit.change(id,value);
    return noErr;
}

OSStatus open(void* self, AudioComponentInstance instance) {
    try {
        auto* plugin = static_cast<Plugin*>(self);
        plugin->unit = new Unit;
        plugin->unit->instance = instance;
        return noErr;
    } catch (const std::bad_alloc&) {
        return memFullErr;
    }
}

OSStatus close(void* self) {
    auto* plugin = static_cast<Plugin*>(self);
    delete plugin->unit;
    delete plugin;
    return noErr;
}

OSStatus initialize(void* self) { return unitOf(self).initialize(); }

OSStatus uninitialize(void* self) {
    auto& unit = unitOf(self);
    unit.initialized = false;
    unit.eventCount = 0;
    unit.ramps = {};
    return noErr;
}

OSStatus reset(void* self, AudioUnitScope scope, AudioUnitElement element) {
    if (!busScope(scope) && scope != kAudioUnitScope_Global) return kAudioUnitErr_InvalidScope;
    if (element != 0) return kAudioUnitErr_InvalidElement;
    auto& unit = unitOf(self);
    if (unit.initialized) unit.resetDSP();
    return noErr;
}

OSStatus render(void* self, AudioUnitRenderActionFlags* flags, const AudioTimeStamp* stamp,
                UInt32 bus, UInt32 frames, AudioBufferList* data) {
    AudioUnitRenderActionFlags local = 0;
    return unitOf(self).render(flags ? *flags : local, stamp, bus, frames, data);
}

OSStatus addPropertyListener(void* self, AudioUnitPropertyID id, AudioUnitPropertyListenerProc fn, void* context) {
    return unitOf(self).addProperty(id, fn, context);
}

OSStatus removePropertyListener(void* self, AudioUnitPropertyID id, AudioUnitPropertyListenerProc fn) {
    return unitOf(self).removeProperty(id, fn, nullptr, false);
}

OSStatus removePropertyListenerWithData(void* self, AudioUnitPropertyID id,
                                        AudioUnitPropertyListenerProc fn, void* context) {
    return unitOf(self).removeProperty(id, fn, context, true);
}

OSStatus addRenderNotify(void* self, AURenderCallback fn, void* context) {
    return unitOf(self).addRender(fn, context);
}

OSStatus removeRenderNotify(void* self, AURenderCallback fn, void* context) {
    return unitOf(self).removeRender(fn, context);
}

AudioComponentMethod lookup(SInt16 selector) {
    switch (selector) {
#define WAIFU_METHOD(name, fn) case kAudioUnit##name##Select: return reinterpret_cast<AudioComponentMethod>(fn)
        WAIFU_METHOD(Initialize, initialize);
        WAIFU_METHOD(Uninitialize, uninitialize);
        WAIFU_METHOD(GetPropertyInfo, getPropertyInfo);
        WAIFU_METHOD(GetProperty, getProperty);
        WAIFU_METHOD(SetProperty, setProperty);
        WAIFU_METHOD(GetParameter, getParameter);
        WAIFU_METHOD(SetParameter, setParameter);
        WAIFU_METHOD(ScheduleParameters, scheduleParameters);
        WAIFU_METHOD(Render, render);
        WAIFU_METHOD(Reset, reset);
        WAIFU_METHOD(AddPropertyListener, addPropertyListener);
        WAIFU_METHOD(RemovePropertyListener, removePropertyListener);
        WAIFU_METHOD(RemovePropertyListenerWithUserData, removePropertyListenerWithData);
        WAIFU_METHOD(AddRenderNotify, addRenderNotify);
        WAIFU_METHOD(RemoveRenderNotify, removeRenderNotify);
#undef WAIFU_METHOD
        default: return nullptr;
    }
}
} // namespace

extern "C" __attribute__((visibility("default"))) AudioComponentPlugInInterface*
WaifuFactory(const AudioComponentDescription* description) {
    if (!description || description->componentType != effectType ||
        description->componentSubType != effectSubtype ||
        description->componentManufacturer != manufacturer) return nullptr;
    auto* plugin = new (std::nothrow) Plugin{{open, close, lookup, nullptr}};
    return plugin ? &plugin->interface : nullptr;
}
