#include "Contract.hpp"

#include <algorithm>
#include <array>
#include <cstddef>
#include <vector>

namespace waifu {
namespace {

constexpr std::size_t channels = 2;
constexpr std::size_t lines = 8;
constexpr double pi = 3.141592653589793;
constexpr float inverseRootEight = 0.3535533905932738f;

struct Room {
    Space controls;
    double preDelayMs;
    double dampingHz;
    double echoDampingHz;
    std::array<double, 3> earlyTimesMs;
    std::array<float, 3> earlyGains;
};

constexpr std::array<Room, 7> baseRooms{{
    {{0.83, 0.11,  62, 0.14, 0.065},  8, 4900, 4000, { 9, 21, 35}, {0.26f, 0.17f, 0.10f}},
    {{2.45, 0.25, 153, 0.28, 0.115}, 21, 4200, 3800, {18, 36, 61}, {0.25f, 0.21f, 0.13f}},
    {{0.38, 0.07,  36, 0.08, 0.040},  3, 2800, 2500, { 5, 11, 18}, {0.24f, 0.11f, 0.06f}},
    {{2.80, 0.27, 117, 0.32, 0.130}, 15, 6550, 5400, {14, 31, 50}, {0.32f, 0.23f, 0.15f}},
    {{0.26, 0.025,105, 0.05, 0.020}, 12, 2350, 2000, {16, 37, 57}, {0.15f, 0.04f, 0.02f}},
    {{4.40, 0.31, 239, 0.30, 0.135}, 33, 3300, 3200, {24, 53, 79}, {0.24f, 0.20f, 0.15f}},
    {{1.60, 0.19, 172, 0.41, 0.160}, 12, 5700, 4850, {12, 31, 72}, {0.28f, 0.16f, 0.14f}},
}};

// Keep each location's early geometry while changing the late field and echo colour.
struct CharacterSpace {
    double decay, reverb, spacing, feedback, echo, air, balance;
};
constexpr CharacterSpace profiles[] = {
    {1, 1, 1, 1, 1, 1, 1},
    {0.84, .83, .87, .80, .76, 1.25, .88},
    {1.18, 1.12, 1.09, 1.16, 1.23, .66, 1.18},
    {1.07, 1.18, .96, .91, .93, .86, .96},
};
constexpr auto makeRooms() {
    std::array<Room, 28> result{};
    for (std::size_t i=0; i<result.size(); ++i) {
        const auto& profile = profiles[i/baseRooms.size()];
        auto& model = result[i];
        model = baseRooms[i%baseRooms.size()];
        model.controls.decay *= profile.decay;
        model.controls.mix *= profile.reverb;
        model.controls.delayMs *= profile.spacing;
        model.controls.feedback *= profile.feedback;
        model.controls.wet *= profile.echo;
        model.dampingHz *= profile.air;
        model.echoDampingHz *= profile.air;
    }
    return result;
}
constexpr auto rooms = makeRooms();

constexpr std::array<double, lines> lineTimesMs{29.73, 33.31, 38.41, 43.61, 48.71, 53.87, 59.29, 67.03};
constexpr std::array<float, lines> leftSigns{1, 1, -1, -1, 1, 1, -1, -1};
constexpr std::array<float, lines> rightSigns{1, -1, 1, -1, -1, 1, -1, 1};

std::size_t roomIndex(int place, int character) {
    return static_cast<std::size_t>(std::clamp(place, 0, 6)) + baseRooms.size() * std::clamp(character, 0, 3);
}

float silenceFloor(float sample) {
    return std::abs(sample) < 1e-24f ? 0.0f : sample;
}

float filterAmount(double hz, double rate) {
    return static_cast<float>(1.0 - std::exp(-2.0 * pi * std::min(hz, 0.45 * rate) / rate));
}

struct Ring {
    std::vector<float> data;
    std::size_t writeIndex = 0;

    void prepare(std::size_t length) {
        data.assign(length, 0.0f);
        writeIndex = 0;
    }

    void reset() noexcept {
        std::fill(data.begin(), data.end(), 0.0f);
        writeIndex = 0;
    }

    float read(double lag) const {
        const auto whole = static_cast<std::size_t>(lag);
        const auto index = writeIndex >= whole ? writeIndex - whole : data.size() + writeIndex - whole;
        const auto previous = index > 0 ? index - 1 : data.size() - 1;
        const auto fraction = static_cast<float>(lag - static_cast<double>(whole));
        return data[index] + fraction * (data[previous] - data[index]);
    }

    float oldest() const {
        return data[writeIndex];
    }

    void write(float sample) {
        data[writeIndex] = silenceFloor(sample);
        if (++writeIndex == data.size()) {
            writeIndex = 0;
        }
    }
};

struct Diffuser {
    Ring ring;

    float process(float input) {
        constexpr float gain = 0.57f;
        const float delayed = ring.oldest();
        const float output = delayed - gain * input;
        ring.write(input + gain * output);
        return output;
    }
};

struct PreparedRoom {
    double preDelay = 0;
    double echoLag = 0;
    std::array<std::array<double, 3>, channels> earlyLag{};
    float damping = 0;
    float echoDamping = 0;
    std::array<float, lines> lineGain{};
};

void hadamard(std::array<float, lines>& samples) {
    for (std::size_t step = 1; step < lines; step *= 2) {
        for (std::size_t start = 0; start < lines; start += 2 * step) {
            for (std::size_t offset = 0; offset < step; ++offset) {
                auto& low = samples[start + offset];
                auto& high = samples[start + offset + step];
                const float difference = low - high;
                low += high;
                high = difference;
            }
        }
    }
}

float blend(float a, float b, float progress) {
    return a + (b - a) * progress;
}

} // namespace

Space spaceFor(int place, int character) {
    return rooms[roomIndex(place, character)].controls;
}

struct SpaceDSP::Impl {
    std::array<Ring, channels> earlyHistory;
    std::array<Ring, channels> echoHistory;
    std::array<std::array<Diffuser, 2>, channels> diffusers;
    std::array<Ring, lines> lateHistory;
    std::array<float, lines> lateFiltered{};
    std::array<float, channels> echoFiltered{};
    std::array<PreparedRoom, rooms.size()> prepared{};
    std::size_t from = 0;
    std::size_t to = 0;
    int transitionLength = 1;
    int transitionFrame = 1;
    double pan = 0.5;
    double panStep = 1.0;
    bool initialized = false;
    bool ready = false;

    void prepare(double rate) {
        ready = false;
        const double samplesPerMs = rate * 0.001;
        const auto lengthFor = [samplesPerMs](double ms) {
            return static_cast<std::size_t>(std::ceil(ms * samplesPerMs)) + 2;
        };

        for (std::size_t channel = 0; channel < channels; ++channel) {
            earlyHistory[channel].prepare(lengthFor(90));
            echoHistory[channel].prepare(lengthFor(265));
            diffusers[channel][0].ring.prepare(lengthFor(channel == 0 ? 4.71 : 5.53));
            diffusers[channel][1].ring.prepare(lengthFor(channel == 0 ? 8.83 : 7.73));
        }
        std::array<double, lines> durations{};
        for (std::size_t line = 0; line < lines; ++line) {
            const auto length = lengthFor(lineTimesMs[line]);
            lateHistory[line].prepare(length);
            durations[line] = static_cast<double>(length) / rate;
        }
        for (std::size_t i = 0; i < rooms.size(); ++i) {
            const auto& room = rooms[i];
            auto& model = prepared[i];
            model.preDelay = room.preDelayMs * samplesPerMs;
            model.echoLag = room.controls.delayMs * samplesPerMs;
            for (std::size_t tap = 0; tap < room.earlyTimesMs.size(); ++tap) {
                model.earlyLag[0][tap] = room.earlyTimesMs[tap] * samplesPerMs;
                model.earlyLag[1][tap] = (room.earlyTimesMs[tap] + 1.3 + 1.7 * tap) * samplesPerMs;
            }
            model.damping = filterAmount(room.dampingHz, rate);
            model.echoDamping = filterAmount(room.echoDampingHz, rate);
            for (std::size_t line = 0; line < lines; ++line) {
                model.lineGain[line] = static_cast<float>(std::pow(10.0, -3.0 * durations[line] / room.controls.decay));
            }
        }
        lateFiltered.fill(0.0f);
        echoFiltered.fill(0.0f);
        transitionLength = static_cast<int>(0.060 * rate);
        transitionFrame = transitionLength;
        panStep = 1.0 - std::exp(-1.0 / (0.018 * rate));
        initialized = false;
        ready = true;
    }

    void reset() noexcept {
        for (std::size_t channel = 0; channel < channels; ++channel) {
            earlyHistory[channel].reset();
            echoHistory[channel].reset();
            diffusers[channel][0].ring.reset();
            diffusers[channel][1].ring.reset();
        }
        for (auto& history : lateHistory) {
            history.reset();
        }
        lateFiltered.fill(0.0f);
        echoFiltered.fill(0.0f);
        transitionFrame = transitionLength;
        initialized = false;
    }

    float earlyReflections(std::size_t room, std::size_t channel) const {
        float result = 0.0f;
        for (std::size_t tap = 0; tap < rooms[room].earlyGains.size(); ++tap) {
            const auto source = tap == 1 ? 1 - channel : channel;
            result += rooms[room].earlyGains[tap] * earlyHistory[source].read(prepared[room].earlyLag[channel][tap]);
        }
        return result;
    }

    void process(float& left, float& right, const State& state) {
        const float place = std::isfinite(state.value[Place]) ? std::clamp(state.value[Place], 0.0f, 6.0f) : 0.0f;
        const int character = std::isfinite(state.value[Character]) ?
            int(std::lround(std::clamp(state.value[Character], 0.f, 3.f))) : 0;
        const auto wanted = roomIndex(static_cast<int>(std::lround(place)), character);
        const float panTarget = std::isfinite(state.value[Pan]) ? std::clamp(state.value[Pan], 0.0f, 1.0f) : 0.5f;
        if (!initialized) {
            from = to = wanted;
            pan = panTarget;
            initialized = true;
        }
        if (transitionFrame == transitionLength && wanted != to) {
            from = to;
            to = wanted;
            transitionFrame = 0;
        }
        const bool transitioning = transitionFrame < transitionLength;
        float progress = 1.0f;
        if (transitioning) {
            const float position = static_cast<float>(++transitionFrame) / static_cast<float>(transitionLength);
            progress = position * position * (3.0f - 2.0f * position);
        }

        pan += panStep * (panTarget - pan);
        const double balance = pan * 2.0 - 1.0;
        const double curve = blend(profiles[from/7].balance, profiles[to/7].balance, progress);
        const double position = std::abs(balance);
        const double shaped = position * (1 + (curve - 1) * (1 - position));
        const float farGain = static_cast<float>(std::cos((pi * 0.5) * shaped));
        const std::array<float, channels> input{
            std::isfinite(left) ? left * (balance > 0.0f ? std::max(0.0f, farGain) : 1.0f) : 0.0f,
            std::isfinite(right) ? right * (balance < 0.0f ? std::max(0.0f, farGain) : 1.0f) : 0.0f,
        };

        const auto& oldRoom = prepared[from];
        const auto& newRoom = prepared[to];
        const auto& oldControls = rooms[from].controls;
        const auto& newControls = rooms[to].controls;
        const float damping = blend(oldRoom.damping, newRoom.damping, progress);
        const float echoDamping = blend(oldRoom.echoDamping, newRoom.echoDamping, progress);
        const float echoFeedback = blend(static_cast<float>(oldControls.feedback), static_cast<float>(newControls.feedback), progress);
        const float reverbMix = blend(static_cast<float>(oldControls.mix), static_cast<float>(newControls.mix), progress);
        const float echoMix = blend(static_cast<float>(oldControls.wet), static_cast<float>(newControls.wet), progress);

        std::array<float, channels> early{}, diffuse{}, echo{};
        for (std::size_t channel = 0; channel < channels; ++channel) {
            early[channel] = earlyReflections(to, channel);
            float preDelayed = earlyHistory[channel].read(newRoom.preDelay);
            echo[channel] = echoHistory[channel].read(newRoom.echoLag);
            if (transitioning) {
                early[channel] = blend(earlyReflections(from, channel), early[channel], progress);
                preDelayed = blend(earlyHistory[channel].read(oldRoom.preDelay), preDelayed, progress);
                echo[channel] = blend(echoHistory[channel].read(oldRoom.echoLag), echo[channel], progress);
            }
            diffuse[channel] = diffusers[channel][1].process(diffusers[channel][0].process(preDelayed));
            echoFiltered[channel] = silenceFloor(blend(echoFiltered[channel], echo[channel], echoDamping));
        }
        for (std::size_t channel = 0; channel < channels; ++channel) {
            earlyHistory[channel].write(input[channel]);
            const float echoReturn = 0.76f * echoFiltered[channel] + 0.24f * echoFiltered[1 - channel];
            echoHistory[channel].write(input[channel] + echoFeedback * echoReturn);
        }

        std::array<float, lines> feedback{};
        std::array<float, channels> late{};
        for (std::size_t line = 0; line < lines; ++line) {
            const float reflection = lateHistory[line].oldest();
            late[0] += reflection * leftSigns[line];
            late[1] += reflection * rightSigns[line];
            lateFiltered[line] = silenceFloor(blend(lateFiltered[line], reflection, damping));
            feedback[line] = lateFiltered[line] * blend(oldRoom.lineGain[line], newRoom.lineGain[line], progress);
        }
        hadamard(feedback);
        for (std::size_t line = 0; line < lines; ++line) {
            const float excitation = diffuse[0] * leftSigns[line] + diffuse[1] * rightSigns[line];
            lateHistory[line].write(inverseRootEight * (feedback[line] + 0.56f * excitation));
        }

        const float dry = 1.0f - reverbMix - echoMix;
        left = dry * input[0] + reverbMix * (early[0] + inverseRootEight * late[0]) + echoMix * echo[0];
        right = dry * input[1] + reverbMix * (early[1] + inverseRootEight * late[1]) + echoMix * echo[1];
    }
};

SpaceDSP::SpaceDSP() : p(new Impl) {}

SpaceDSP::~SpaceDSP() {
    delete p;
}

void SpaceDSP::prepare(double rate) {
    sr = std::isfinite(rate) ? std::clamp(rate, 8000.0, 384000.0) : 48000.0;
    p->prepare(sr);
}

void SpaceDSP::reset() noexcept {
    p->reset();
}

void SpaceDSP::process(float& left, float& right, const State& state) {
    if (p->ready) {
        p->process(left, right, state);
    }
}

} // namespace waifu
