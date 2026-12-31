#include "Contract.hpp"
#include <algorithm>

namespace waifu {
namespace {
constexpr double pi = 3.141592653589793;
constexpr double silence = 1e-8;
constexpr double maximumMakeup = 12.58925411794167; // 22 dB
constexpr double makeupTransientCeiling = 1.059253725; // 0.5 dB

struct Profile {
    double threshold, ratio, shelf, tape, tube, deessDb, deessHz;
};

constexpr Profile profiles[] = {
    {-30, 4.0, 5.5, 0.30, 0.24,  5, 6500},
    {-24, 3.0, 7.5, 0.19, 0.33,  7, 7200},
    {-33, 5.0, 9.0, 0.41, 0.28, 10, 5700},
    {-28, 4.5, 4.25, 0.29, 0.29, 8, 6900},
};

float unit(float value, float fallback = 0) {
    return std::isfinite(value) ? std::clamp(value, 0.0f, 1.0f) : fallback;
}

int characterIndex(float value) {
    return std::isfinite(value) ? int(std::lround(std::clamp(value, 0.0f, 3.0f))) : 0;
}

double step(double seconds, double sampleRate) {
    return -std::expm1(-1.0 / (seconds * sampleRate));
}

double linearGain(double db) {
    return std::pow(10.0, db / 20.0);
}

double followedPeak(double input, double previous, double decay) {
    return input < silence && previous < silence ? 0 : std::max(input, previous * decay);
}

double highPass(double input, double& state, double pole) {
    const double output = (input - state) * pole;
    state += 2 * (input - state) * (1 - pole);
    if (std::abs(state) < 1e-20) state = 0;
    return output;
}
}

Tone toneFor(const State& state) {
    const Profile& profile = profiles[characterIndex(state.value[Character])];
    const double hug = unit(state.value[Hug]);
    const double time = unit(state.value[Time], 12.0f / 23);
    const double warmth = unit(state.value[Warmth]);
    const double brightness = std::cos(2 * pi * (time * 23 - 12) / 24);
    return {
        -12 + (profile.threshold + 12) * hug,
        1 + (profile.ratio - 1) * hug,
        -0.25 * profile.shelf * brightness,
        profile.tape * warmth,
        profile.tube * warmth,
        profile.deessDb * unit(state.value[Stroke]),
        std::isfinite(state.value[DeessHz]) ? std::clamp(double(state.value[DeessHz]), 3000.0, 10000.0) : 6500.0,
        1.15 * brightness * (0.88 + 0.08 * characterIndex(state.value[Character])),
        -1.5 * brightness * (0.88 + 0.08 * characterIndex(state.value[Character])),
        3.0 + brightness, 0.55 + 0.04 * characterIndex(state.value[Character]),
        0.85 + 0.06 * characterIndex(state.value[Character]), 0.85 + 0.04 * characterIndex(state.value[Character]),
    };
}

void ToneDSP::updateTargets(const State& state) {
    const float hug = unit(state.value[Hug]), time = unit(state.value[Time], 12.0f / 23);
    const float warmth = unit(state.value[Warmth]), stroke = unit(state.value[Stroke]);
    const int character = characterIndex(state.value[Character]);
    if (hug == lastHug && time == lastTime && warmth == lastWarmth &&
        stroke == lastStroke && state.value[DeessHz] == lastDeessHz && character == lastCharacter) return;

    const bool initialState = lastCharacter < 0;
    lastHug = hug;
    lastTime = time;
    lastWarmth = warmth;
    lastStroke = stroke;
    lastCharacter = character;
    lastDeessHz = state.value[DeessHz];
    const Tone tone = toneFor(state);
    target.threshold = linearGain(tone.threshold);
    target.compression = 1 - 1 / tone.ratio;
    const auto mix=cutWeights(tone.lowCutOrder);
    target.cut3=mix[1];
    target.cut4=mix[2];
    auto coefficients = [&](int index, double frequency, double q, double db, int kind) {
        const double w = 2*pi*std::min(frequency, sampleRate * 0.45)/sampleRate;
        const double c=std::cos(w), sn=std::sin(w), A=std::pow(10.0,db/40.0);
        double b0,b1,b2,a0,a1,a2;
        if (kind == 0) {
            const double alpha=sn/(2*q);
            b0=(1+c)/2; b1=-(1+c); b2=b0; a0=1+alpha; a1=-2*c; a2=1-alpha;
        } else if (kind == 1) {
            const double alpha=sn/(2*q);
            b0=1+alpha*A; b1=-2*c; b2=1-alpha*A; a0=1+alpha/A; a1=-2*c; a2=1-alpha/A;
        } else {
            const double alpha=sn/2*std::sqrt((A+1/A)*(1/q-1)+2), beta=2*std::sqrt(A)*alpha;
            b0=A*((A+1)+(A-1)*c+beta); b1=-2*A*((A-1)+(A+1)*c); b2=A*((A+1)+(A-1)*c-beta);
            a0=(A+1)-(A-1)*c+beta; a1=2*((A-1)-(A+1)*c); a2=(A+1)-(A-1)*c-beta;
        }
        filters[index].target={b0/a0,b1/a0,b2/a0,a1/a0,a2/a0};
    };
    coefficients(0,80,0.7071067811865476,0,0);
    cutFilters[0].target=filters[0].target;
    coefficients(0,80,1.0,0,0);
    cutFilters[1].target=filters[0].target;
    coefficients(0,80,0.541196100146197,0,0);
    cutFilters[2].target=filters[0].target;
    coefficients(0,80,1.306562964876377,0,0);
    coefficients(1,250,tone.lowQ,tone.lowBellDb,1);
    coefficients(2,2000,tone.midQ,tone.midBellDb,1);
    coefficients(3,8000,tone.shelfSlope,tone.highShelfDb,2);
    target.tape = tone.tape;
    target.tube = tone.tube;
    target.deess = tone.deessDb;
    // Keep the digital crossover inside the passband at low host sample rates.
    const double cutoff = std::min(tone.deessHz, 0.4 * sampleRate);
    target.deessPole = 1 / (1 + std::tan(pi * cutoff / sampleRate));
    if (initialState) { current = target; for (auto& filter : filters) filter.current = filter.target; for (auto& filter : cutFilters) filter.current = filter.target; }
}

void ToneDSP::prepare(double rate) {
    sampleRate = std::isfinite(rate) ? std::clamp(rate, 8000.0, 384000.0) : 48000;
    controlStep = step(0.015, sampleRate);
    for (auto& filter : filters) filter = {};
    for (auto& filter : cutFilters) filter = {};
    compAttack = step(0.008, sampleRate);
    compRelease = step(0.100, sampleRate);
    peakDecay = std::exp(-1 / (0.065 * sampleRate));
    makeupRise = step(0.100, sampleRate);
    makeupFall = step(0.050, sampleRate);
    deessAttack = step(0.002, sampleRate);
    deessRelease = step(0.045, sampleRate);
    envelope = inputPeak = compressedPeak = deessBand = deessFull = 0;
    makeup = 1;
    for (unsigned channel = 0; channel < 2; ++channel)
        deessLow[channel] = deessDetectorLow[channel] = cutFirst[channel] = 0;

    lastCharacter = -1;
}

void ToneDSP::process(float& left, float& right, const State& state) {
    updateTargets(state);
    current.threshold += controlStep * (target.threshold - current.threshold);
    current.compression += controlStep * (target.compression - current.compression);
    current.cut3 += controlStep * (target.cut3 - current.cut3);
    current.cut4 += controlStep * (target.cut4 - current.cut4);
    for (auto& f : filters) {
        f.current.b0 += controlStep*(f.target.b0-f.current.b0); f.current.b1 += controlStep*(f.target.b1-f.current.b1);
        f.current.b2 += controlStep*(f.target.b2-f.current.b2); f.current.a1 += controlStep*(f.target.a1-f.current.a1); f.current.a2 += controlStep*(f.target.a2-f.current.a2);
    }
    current.tape += controlStep * (target.tape - current.tape);
    current.tube += controlStep * (target.tube - current.tube);
    current.deess += controlStep * (target.deess - current.deess);
    current.deessPole += controlStep * (target.deessPole - current.deessPole);

    double x[2] = {left, right};
    double high[2];
    double full = 0, sibilance = 0;
    for (unsigned channel = 0; channel < 2; ++channel) {
        double& value = x[channel];
        auto run = [channel](double in, Filter& f) {
            const auto& c = f.current;
            const double out=c.b0*in+f.z1[channel];
            f.z1[channel]=c.b1*in-c.a1*out+f.z2[channel];
            f.z2[channel]=c.b2*in-c.a2*out;
            if (std::abs(f.z1[channel])<1e-20) f.z1[channel]=0;
            if (std::abs(f.z2[channel])<1e-20) f.z2[channel]=0;
            return out;
        };
        // Keep all orders running so switching never starts with stale filter state.
        const double second=run(value,cutFilters[0]);
        const double pole=1/(1+std::tan(pi*80/sampleRate));
        const double third=highPass(run(value,cutFilters[1]),cutFirst[channel],pole);
        const double fourth=run(run(value,cutFilters[2]),filters[0]);
        value=second+(third-second)*current.cut3+(fourth-second)*current.cut4;
        for(int i=1;i<4;++i) value=run(value,filters[i]);

        high[channel] = highPass(value, deessLow[channel], current.deessPole);
        const double detected = highPass(high[channel], deessDetectorLow[channel], current.deessPole);
        full = std::max(full, std::abs(value));
        sibilance = std::max(sibilance, std::abs(detected));
    }
    deessBand += (sibilance - deessBand) * (sibilance > deessBand ? deessAttack : deessRelease);
    deessFull += (full - deessFull) * (full > deessFull ? deessAttack : deessRelease);
    if (deessBand < 1e-20) deessBand = 0;
    if (deessFull < 1e-20) deessFull = 0;
    if (current.deess > 1e-6 && deessBand > 0.0025) {
        const double spectralShare = deessBand / std::max(deessFull, silence);
        const double activation = std::clamp((spectralShare - 0.12) / 0.45, 0.0, 1.0);
        const double audibility = std::clamp((deessBand - 0.0025) / 0.0225, 0.0, 1.0);
        const double reduction = 1 - linearGain(-current.deess * activation * audibility);
        for (unsigned channel = 0; channel < 2; ++channel)
            x[channel] -= reduction * high[channel];
    }

    const double peak = std::max(std::abs(x[0]), std::abs(x[1]));
    envelope += (peak - envelope) * (peak > envelope ? compAttack : compRelease);
    if (envelope < 1e-20) envelope = 0;
    const double compressionGain = envelope > current.threshold && current.compression > 1e-8
        ? std::pow(current.threshold / envelope, current.compression) : 1;

    // Compare linked peak envelopes on the two sides of the gain computer.
    // Slow makeup restores level while the compressor still catches faster peaks.
    const double reducedPeak = peak * compressionGain;
    inputPeak = followedPeak(peak, inputPeak, peakDecay);
    compressedPeak = followedPeak(reducedPeak, compressedPeak, peakDecay);
    const double wantedMakeup = compressedPeak > silence
        ? std::clamp(inputPeak / compressedPeak, 1.0, maximumMakeup) : 1;
    makeup += (wantedMakeup - makeup) * (wantedMakeup > makeup ? makeupRise : makeupFall);
    const double gain = std::min(compressionGain * makeup, makeupTransientCeiling);

    constexpr double tubeBias = 0.19;
    const double tubeIdle = std::tanh(tubeBias);
    const double tubeScale = 1.7 * (1 - tubeIdle * tubeIdle);
    for (double& value : x) {
        value *= gain;
        // Parallel, unity-slope curves keep quiet signals close to the dry path.
        if (current.tape > 1e-7) {
            const double tape = std::tanh(2.1 * value) / 2.1;
            const double tube = (std::tanh(1.7 * value + tubeBias) - tubeIdle) / tubeScale;
            value += current.tape * (tape - value) + current.tube * (tube - value);
        }
    }
    left = float(x[0]);
    right = float(x[1]);
}
}
