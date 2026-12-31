#include "../Sources/Contract.hpp"
#include "Check.hpp"
#include <algorithm>
#include <cstdio>
#include <complex>

using namespace waifu;

namespace {
constexpr double twoPi = 6.283185307179586;
constexpr int rate = 48000;

State settings(int character, int hour, float hug = 0, float warmth = 0, float stroke = 0) {
    State state;
    state.value[Character] = float(character);
    state.value[Time] = hour / 23.0f;
    state.value[Hug] = hug;
    state.value[Warmth] = warmth;
    state.value[Stroke] = stroke;
    return state;
}

double eqGainAt80(const Tone& tone) {
    using C=std::complex<double>;
    const C z=std::exp(C(0,-twoPi*80/rate));
    auto band=[&](double freq,double q,double db,bool shelf) {
        const double w=twoPi*freq/rate, c=std::cos(w), sn=std::sin(w), A=std::pow(10.0,db/40);
        double b0,b1,b2,a0,a1,a2;
        if (!shelf) { const double alpha=sn/(2*q); b0=1+alpha*A;b1=-2*c;b2=1-alpha*A;a0=1+alpha/A;a1=-2*c;a2=1-alpha/A; }
        else { const double alpha=sn/2*std::sqrt((A+1/A)*(1/q-1)+2), beta=2*std::sqrt(A)*alpha;
            b0=A*((A+1)+(A-1)*c+beta);b1=-2*A*((A-1)+(A+1)*c);b2=A*((A+1)+(A-1)*c-beta);
            a0=(A+1)-(A-1)*c+beta;a1=2*((A-1)-(A+1)*c);a2=(A+1)-(A-1)*c-beta; }
        return (b0+b1*z+b2*z*z)/(a0+a1*z+a2*z*z);
    };
    return 20*std::log10(std::abs(band(250,tone.lowQ,tone.lowBellDb,false)*band(2000,tone.midQ,tone.midBellDb,false)*band(8000,tone.shelfSlope,tone.highShelfDb,true)));
}

struct Measurement {
    double rmsDb, peakDb, harmonicPercent;
};

Measurement measure(int frequency, const State& state, double amplitude = 0.5, int sampleRate = rate) {
    ToneDSP dsp;
    dsp.prepare(sampleRate);
    double energy = 0, peak = 0, fundamentalSine = 0, fundamentalCosine = 0, mean = 0;
    const int window = sampleRate / 2;
    for (int i = 0; i < sampleRate * 2; ++i) {
        const double phase = twoPi * frequency * i / sampleRate;
        float left = float(amplitude * std::sin(phase)), right = left;
        dsp.process(left, right, state);
        CHECK(left == right && std::isfinite(left));
        if (i < sampleRate * 2 - window) continue;
        energy += left * left;
        peak = std::max(peak, std::abs(double(left)));
        fundamentalSine += left * std::sin(phase);
        fundamentalCosine += left * std::cos(phase);
        mean += left;
    }
    mean /= window;
    const double totalAc = energy / window - mean * mean;
    const double fundamental = 2 * (fundamentalSine * fundamentalSine + fundamentalCosine * fundamentalCosine) /
        (double(window) * window);
    return {20 * std::log10(std::sqrt(2 * energy / window) / amplitude),
            20 * std::log10(peak / amplitude),
            100 * std::sqrt(std::max(0.0, totalAc - fundamental) / fundamental)};
}

double burstAttenuation() {
    ToneDSP dsp;
    dsp.prepare(rate);
    const State state = settings(0, 6, 1);
    double energy = 0, dryEnergy = 0;
    for (int i = 0; i < rate * 2; ++i) {
        const bool burst = i >= rate && i < rate + rate / 16;
        const float input = float((burst ? 0.75 : 0.05) * std::sin(twoPi * 1000 * i / rate));
        float left = input, right = input * 0.25f;
        dsp.process(left, right, state);
        CHECK(std::isfinite(left));
        CHECK(std::abs(right - left * 0.25f) < 1e-6);
        if (burst && i >= rate + rate / 40) {
            energy += left * left;
            dryEnergy += input * input;
        }
    }
    return 10 * std::log10(energy / dryEnergy);
}

void verifySilenceAndRateChanges() {
    ToneDSP dsp;
    for (const int sampleRate : {8000, 44100, 48000, 96000, 192000}) {
        dsp.prepare(sampleRate);
        const State state = settings(2, 12, 1, 1, 1);
        for (int i = 0; i < sampleRate / 40; ++i) {
            float left = i == 0 ? 1.f : 0.f, right = 0;
            dsp.process(left, right, state);
            CHECK(std::isfinite(left) && right == 0 && std::abs(left) < 2);
        }
        for (int i = 0; i < sampleRate / 2; ++i) {
            float left = 0, right = 0;
            dsp.process(left, right, state);
            CHECK(std::isfinite(left) && right == 0);
        }
    }
}

void verifyAutomation() {
    ToneDSP automated;
    ToneDSP unchanged;
    automated.prepare(rate);
    unchanged.prepare(rate);
    const State neutral = settings(0, 6);
    const State night = settings(2, 0);
    double difference = 0;
    for (int i = 0; i < rate / 5; ++i) {
        const bool transition = i >= rate / 10;
        const float input = float(0.5 * std::sin(twoPi * 10000 * (i + 1) / rate));
        float left = input, right = input;
        float reference = input, referenceRight = input;
        automated.process(left, right, transition ? night : neutral);
        unchanged.process(reference, referenceRight, neutral);
        CHECK(std::isfinite(left) && left == right);
        if (i == rate / 10) CHECK(std::abs(left - reference) < 0.004);
        if (i >= rate * 3 / 20) difference = std::max(difference, std::abs(double(left - reference)));
    }
    CHECK(difference > 0.04);
}
}

int main() {
    double precedingShelf = toneFor(settings(0, 0)).highShelfDb;
    for (int hour = 1; hour <= 23; ++hour) {
        const double shelf = toneFor(settings(0, hour)).highShelfDb;
        CHECK(hour <= 12 ? shelf < precedingShelf : shelf > precedingShelf);
        precedingShelf = shelf;
    }
    CHECK(toneFor(settings(0, 23)).highShelfDb > 1);
    CHECK(std::abs(toneFor(settings(0, 6)).highShelfDb) < 1e-6);

    for (int hour=0; hour<24; ++hour) {
        auto state=settings(0,hour);
        const auto cutoff=measure(80,state);
        const double cutOnly=cutoff.rmsDb-eqGainAt80(toneFor(state));
        CHECK(std::isfinite(cutOnly) && cutOnly > -3.8 && cutOnly < -2.99);
        if (hour==0 || hour==6 || hour==12 || hour==18) CHECK(std::abs(cutOnly+3.0103)<0.02);
        std::printf("%02d시 80 Hz 전체 %+.2f dB, EQ 보정 Low Cut %+.2f dB\n",hour,cutoff.rmsDb,cutOnly);
    }
    for (int hour : {0, 6, 12, 18}) {
        const auto low20=measure(20,settings(0,hour));
        const auto low40=measure(40,settings(0,hour));
        std::printf("%02d시 Low Cut 20→40 Hz: %+.2f dB/oct\n",hour,low40.rmsDb-low20.rmsDb);
        CHECK(low40.rmsDb-low20.rmsDb > 9.0);
    }
    CHECK(measure(40,settings(0,12)).rmsDb < measure(40,settings(0,0)).rmsDb - 5);
    for (int hour : {0, 6, 12, 18}) {
        const Tone t = toneFor(settings(0,hour));
        CHECK(std::abs(t.lowCutOrder - (hour == 0 ? 2 : hour == 12 ? 4 : 3)) < 1e-5);
    }
    for (int character = 0; character < 4; ++character) {
        const State all = settings(character, 12, 1, 1, 1);
        const Tone profile = toneFor(all);
        for (int other = 0; other < character; ++other) {
            const Tone previous = toneFor(settings(other, 12, 1, 1, 1));
            CHECK(profile.threshold != previous.threshold && profile.ratio != previous.ratio);
            CHECK(profile.highShelfDb != previous.highShelfDb && profile.deessDb != previous.deessDb);
            CHECK(profile.tape != previous.tape && profile.tube != previous.tube);
        }

        for(int hz:{250,2000,8000}) {
            double day=measure(hz,settings(character,12)).rmsDb;
            double night=measure(hz,settings(character,0)).rmsDb;
            CHECK(hz==250 ? (day>0 && night<0) : (day<0 && night>0));
        }
        State manual=settings(character,6,0,0,1);
        manual.value[DeessHz]=3000;
        double lower=measure(6000,manual).rmsDb;
        manual.value[DeessHz]=10000;
        double upper=measure(6000,manual).rmsDb;
        CHECK(lower<upper-1.);
        const Measurement noon = measure(10000, settings(character, 12));
        const Measurement midnight = measure(10000, settings(character, 0));
        const Measurement low = measure(100, settings(character, 12));
        const Measurement hug = measure(1000, settings(character, 6, 1));
        const Measurement mildWarmth = measure(1000, settings(character, 6, 0, 0.4f));
        const Measurement warmth = measure(1000, settings(character, 6, 0, 1));
        const Measurement deess = measure(10000, settings(character, 6, 0, 0, 1));
        const Measurement deessLow = measure(1000, settings(character, 6, 0, 0, 1));
        const Measurement deessFaint = measure(10000, settings(character, 6, 0, 0, 1), 0.001);
        std::printf("%d — 정오 %+5.2f, 자정 %+5.2f, 저역 %+5.2f, 보정 피크 %+5.2f dB, "
                    "Saturation 고조파 %.2f%%→%.2f%%, De-esser %+5.2f dB\n",
                    character, noon.rmsDb, midnight.rmsDb, low.rmsDb, hug.peakDb,
                    mildWarmth.harmonicPercent, warmth.harmonicPercent, deess.rmsDb);
        CHECK(noon.rmsDb < -0.5 && midnight.rmsDb > 0.5 && low.rmsDb < 0.5);
        CHECK(std::abs(hug.peakDb) < 2.5);
        CHECK(warmth.harmonicPercent > 2 && warmth.harmonicPercent < 8 &&
              warmth.harmonicPercent > mildWarmth.harmonicPercent * 2);
        CHECK(deess.rmsDb < -2 && std::abs(deessLow.rmsDb) < 0.5 && std::abs(deessFaint.rmsDb) < 0.5);
    }

    // At maximum input the 22 dB makeup limit can leave some peak reduction.
    const Measurement cappedHug = measure(1000, settings(2, 6, 1), 0.99);
    CHECK(cappedHug.peakDb < -2 && cappedHug.peakDb > -8);
    const double burst = burstAttenuation();
    std::printf("짧은 피크 압축 %+5.2f dB\n", burst);
    CHECK(burst < -4);
    verifySilenceAndRateChanges();
    verifyAutomation();
}
