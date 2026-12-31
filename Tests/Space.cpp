#include "Contract.hpp"
#include <algorithm>
#include "Check.hpp"
#include <cmath>
#include <cstdio>
#include <limits>

int main() {
    waifu::SpaceDSP dsp;
    dsp.reset();
    float left = 1.0f, right = 0.0f;
    waifu::State state;
    dsp.process(left, right, state);
    CHECK(left == 1.0f && right == 0.0f);
    constexpr int rate = 48000;
    for (int place = 0; place < 7; ++place) {
        dsp.prepare(rate);
        state.value[waifu::Place] = static_cast<float>(place);
        state.value[waifu::Pan] = 0.5f;
        const auto room = waifu::spaceFor(place);
        const int echoIndex = static_cast<int>(room.delayMs * rate / 1000.0);
        double earlyEnergy = 0, tailEnergy = 0, peak = 0, echoSample = 0;
        for (int i = 0; i < 6 * rate; ++i) {
            left = i == 0 ? 1.0f : 0;
            right = 0;
            dsp.process(left, right, state);
            CHECK(std::isfinite(left) && std::isfinite(right));
            if (i == 0) {
                CHECK(std::abs(left - (1 - room.mix - room.wet)) < 1e-6 && right == 0);
            }
            if (i > 0 && i < rate / 250) {
                CHECK(left == 0 && right == 0);
            }
            if (i == echoIndex) {
                echoSample = left;
                CHECK(std::abs(left - room.wet) < 0.045);
            }
            if (i > 0 && i < rate / 2) earlyEnergy += left * left + right * right;
            if (i >= rate) tailEnergy += left * left + right * right;
            peak = std::max({peak, std::abs(double(left)), std::abs(double(right))});
        }
        std::printf("%d peak %.6f echo %.6f energy[0,.5] %.8f energy[1,6] %.8f\n", place, peak, echoSample, earlyEnergy, tailEnergy);
        CHECK(earlyEnergy > 0 && peak < 1.01);
        dsp.reset();
        left = right = 0;
        dsp.process(left, right, state);
        CHECK(left == 0 && right == 0);
    }

    for(int place=0;place<7;place++) {
        float peaks[4]={};
        for(int person=0;person<4;person++) {
            dsp.reset();
            state.value[waifu::Place]=place;
            state.value[waifu::Character]=person;
            state.value[waifu::Pan]=.75f;
            auto room=waifu::spaceFor(place, person);
            CHECK(room.delayMs<265 && room.mix+room.wet<1.0 && room.feedback<1.0);
            left=right=1;
            dsp.process(left,right,state);
            CHECK(std::abs(right-(1-room.mix-room.wet))<1e-6);
            peaks[person]=left/right;
            for(int previous=0;previous<person;previous++) {
                auto other=waifu::spaceFor(place, previous);
                CHECK(std::abs(peaks[previous]-peaks[person])>.001f);
                CHECK(room.decay!=other.decay && room.delayMs!=other.delayMs && room.feedback!=other.feedback);
            }
        }
    }
    std::puts("네 캐릭터의 28개 장소 조합과 Pan 응답 검사 통과");
    for (int rate : {8000, 44100, 96000, 384000}) {
        dsp.prepare(rate);
        double peak = 0, jump = 0;
        float previousLeft = 0, previousRight = 0;
        for (int i = 0; i < rate; ++i) {
            if (i % 97 == 0) {
                state.value[waifu::Character] = (i / 291) % 4;
                state.value[waifu::Place] = static_cast<float>((i / 97) % 7);
                state.value[waifu::Pan] = static_cast<float>((i / 97) % 2);
            }
            left = right = 0.4f * std::sin(6.283185307 * 150 * i / rate);
            dsp.process(left, right, state);
            CHECK(std::isfinite(left) && std::isfinite(right));
            peak = std::max({peak, std::abs(double(left)), std::abs(double(right))});
            jump = std::max({jump, std::abs(double(left - previousLeft)), std::abs(double(right - previousRight))});
            previousLeft = left;
            previousRight = right;
        }
        std::printf("%d Hz stress peak %.6f maximum sample step %.6f\n", rate, peak, jump);
        CHECK(peak < 0.65 && jump < 0.08);
    }
    dsp.reset();
    state.value[waifu::Pan] = 1;
    left = right = 0.1f;
    dsp.process(left, right, state);
    CHECK(std::abs(left) < 1e-8 && right > 0.04);
    dsp.reset();
    state.value[waifu::Pan] = std::numeric_limits<float>::quiet_NaN();
    state.value[waifu::Place] = std::numeric_limits<float>::infinity();
    left = right = 0.1f;
    dsp.process(left, right, state);
    CHECK(std::isfinite(left) && left == right);
}
