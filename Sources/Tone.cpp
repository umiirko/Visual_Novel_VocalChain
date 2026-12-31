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
        profile.shelf * brightness,
        profile.tape * warmth,
        profile.tube * warmth,
        profile.deessDb * unit(state.value[Stroke]),
        profile.deessHz,
    };
}

void ToneDSP::updateTargets(const State& state) {
    const float hug = unit(state.value[Hug]), time = unit(state.value[Time], 12.0f / 23);
    const float warmth = unit(state.value[Warmth]), stroke = unit(state.value[Stroke]);
    const int character = characterIndex(state.value[Character]);
    if (hug == lastHug && time == lastTime && warmth == lastWarmth &&
        stroke == lastStroke && character == lastCharacter) return;

    const bool initialState = lastCharacter < 0;
    lastHug = hug;
    lastTime = time;
    lastWarmth = warmth;
    lastStroke = stroke;
    lastCharacter = character;
    const Tone tone = toneFor(state);
    target.threshold = linearGain(tone.threshold);
    target.compression = 1 - 1 / tone.ratio;
    target.shelf = linearGain(tone.highShelfDb);
    target.tape = tone.tape;
    target.tube = tone.tube;
    target.deess = tone.deessDb;
    // Keep the digital crossover inside the passband at low host sample rates.
    const double cutoff = std::min(tone.deessHz, 0.4 * sampleRate);
    target.deessPole = 1 / (1 + std::tan(pi * cutoff / sampleRate));
    if (initialState) current = target;
}

void ToneDSP::prepare(double rate) {
    sampleRate = std::isfinite(rate) ? std::clamp(rate, 8000.0, 384000.0) : 48000;
    controlStep = step(0.015, sampleRate);
    shelfStep = -std::expm1(-2 * pi * 2400 / sampleRate);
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
        shelfLow[channel] = deessLow[channel] = deessDetectorLow[channel] = 0;

    lastCharacter = -1;
}

void ToneDSP::process(float& left, float& right, const State& state) {
    updateTargets(state);
    current.threshold += controlStep * (target.threshold - current.threshold);
    current.compression += controlStep * (target.compression - current.compression);
    current.shelf += controlStep * (target.shelf - current.shelf);
    current.tape += controlStep * (target.tape - current.tape);
    current.tube += controlStep * (target.tube - current.tube);
    current.deess += controlStep * (target.deess - current.deess);
    current.deessPole += controlStep * (target.deessPole - current.deessPole);

    double x[2] = {left, right};
    double high[2];
    double full = 0, sibilance = 0;
    for (unsigned channel = 0; channel < 2; ++channel) {
        double& value = x[channel];
        double& low = shelfLow[channel];
        low += shelfStep * (value - low);
        if (std::abs(low) < 1e-20) low = 0;
        value = low + current.shelf * (value - low);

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
