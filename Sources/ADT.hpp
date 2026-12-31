#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <vector>

namespace waifu {
// Adapted from Tapes Two Engine.hpp SmoothNoise and Motion; the two deck
// coefficients and integration equation are retained. Extra voices receive
// deterministic independent seeds while using their corresponding deck rates.
struct ADTMotion {
    struct Noise {
        uint32_t seed=1; double x=1, a=0, b=0;
        double next(double step) noexcept {
            if (x>=1) { x-=1; a=b; seed^=seed<<13; seed^=seed>>17; seed^=seed<<5; b=seed/2147483648.0-1; }
            const double t=x; x+=step;
            return a+(b-a)*t*t*(3-2*t);
        }
    } slow,fast,level,contact;
    double pos=0,velocity=0,db=0,gain=1;
    void init(int character) noexcept {
        *this=ADTMotion{};
        const uint32_t seed=(character&1 ? 0x0c385a12u : 0x7837549au) ^ (character>=2 ? 0x9e3779b9u : 0u);
        slow.seed=seed; fast.seed=seed^0x2fef4581u; level.seed=seed^0x0aca8775u; contact.seed=seed^0x4578222u;
    }
    void tick(double dt, int deck, double pitch, double amount) noexcept {
        const double raw=.0042*slow.next((deck ? 3.7 : 3.1)*dt)+.0024*fast.next((deck ? 26 : 34)*dt);
        velocity=pitch*raw-4*pos;
        pos+=dt*velocity;
        db=amount*(1.05*level.next((deck ? 5. : 4.3)*dt)+.32*contact.next(21*dt));
        gain=std::exp(.11512925465*db);
    }
};
// Independent, causal tape transport path. Nominal latency is fixed for host
// compensation; position is a deliberate artistic offset around that latency.
class ADT {
public:
    static int latencyForRate(double rate) noexcept {
        const double sr = std::clamp(std::isfinite(rate) ? rate : 48000.0, 8000.0, 384000.0);
        return int(std::lround(sr * .016));
    }
    void prepare(double rate, int character) {
        sr_ = std::clamp(std::isfinite(rate) ? rate : 48000.0, 8000.0, 384000.0);
        character_ = std::clamp(character, 0, 3);
        buffer_.assign(std::size_t(std::ceil(sr_ * .040)) + 8, {});
        coefficient_ = -std::expm1(-1.0 / (sr_ * .035));
        reset();
    }
    void reset() noexcept {
        std::fill(buffer_.begin(), buffer_.end(), std::array<float, 2>{});
        write_ = 0;
        delay_ = latencyForRate(sr_);
        gain_ = 1.0;
        first_=true; cross_=0;
        motion_.init(character_);
        motionMix_ = 0;
    }
    int latency() const noexcept { return latencyForRate(sr_); }
    void process(float& l, float& r, float position, bool multi) noexcept {
        if (buffer_.empty()) return;
        const double pos = std::isfinite(position) ? std::clamp(double(position), 0.0, 1.0) : .5;
        constexpr double offsets[] = {-.00024, .00013, -.00008, .00021};
        constexpr double trims[] = {1.0, .982, 1.012, .991};
        const double desired = latency() + (multi ? sr_ * ((pos - .5) * .024 + offsets[character_]) : 0.0);
        // Do not sweep the read head over an entire voice swap. Crossfade
        // two fixed taps for jumps, then follow continuous moves normally.
        if(first_) { delay_=desired; first_=false; }
        if(!cross_ && std::abs(desired-delay_)>sr_*.002) {
            previous_=delay_;
            delay_=desired;
            cross_=length_=int(std::round(.018*sr_));
        }
        if(!cross_) delay_ += coefficient_ * (desired - delay_);
        gain_ += coefficient_ * ((multi ? trims[character_] : 1.0) - gain_);
        motionMix_ += coefficient_ * ((multi ? 1.0 : 0.0) - motionMix_);
        motion_.tick(1.0/sr_, character_ & 1, .22, .15);
        // Tapes Two uses delay = base - 1000*pos milliseconds.
        const double effectiveDelay = delay_ - sr_ * motion_.pos * motionMix_;
        const double effectiveGain = gain_ * (1.0 + (motion_.gain - 1.0) * motionMix_);
        buffer_[write_] = {l, r};
        auto sample=[&](double delay,int channel) {
            const auto whole=std::size_t(delay);
            const auto a=(write_+buffer_.size()-whole)%buffer_.size();
            const auto b=(a+buffer_.size()-1)%buffer_.size();
            return buffer_[a][channel]+(delay-whole)*(buffer_[b][channel]-buffer_[a][channel]);
        };
        const double t=cross_ ? double(cross_)/length_ : 0.;
        const double old=t*t*(3.-2.*t);
        for(int ch=0;ch<2;++ch) {
            double x=sample(effectiveDelay,ch);
            if(cross_) x+=old*(sample(previous_-sr_*motion_.pos*motionMix_,ch)-x);
            (ch?r:l)=float(effectiveGain*x);
        }
        if(cross_) --cross_;
        write_ = (write_ + 1) % buffer_.size();
    }
private:
    std::vector<std::array<float, 2>> buffer_;
    std::size_t write_ = 0;
    double sr_ = 48000, delay_ = 768, gain_ = 1, motionMix_ = 0, coefficient_ = 0;
    ADTMotion motion_;
    bool first_=true;
    double previous_=0;
    int cross_=0,length_=0;
    int character_ = 0;
};
}
