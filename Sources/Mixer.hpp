#pragma once
#include "Ensemble.hpp"
#include "Pitch.hpp"
#include "ADT.hpp"
#include <vector>
#include <array>

namespace waifu {
struct Mixer {
    struct Path {
        PitchDSP pitch;
        ADT tape;
        ToneDSP tone;
        SpaceDSP space;
        float gain=0;
    } paths[4];
    std::vector<std::array<float,2>> dry;
    size_t cursor=0;
    float fade=0, clean=0;
    bool first=true;
    static double latency(double sr) {
        return PitchDSP::latencyForRate(sr)+double(ADT::latencyForRate(sr))/sr;
    }
    void prepare(double sr) {
        for(int i=0;i<4;++i) {
            auto& p=paths[i];
            p.pitch.prepare(sr);
            p.tape.prepare(sr,i);
            p.space.prepare(sr);
        }
        dry.resize(std::lround(sr*latency(sr)));
        fade=float(1/(sr*.025));
    }
    void reset(double sr) {
        for(auto& p:paths) {
            p.pitch.reset(); p.tape.reset(); p.space.reset(); p.tone.prepare(sr);
            p.gain=0;
        }
        std::fill(dry.begin(),dry.end(),std::array<float,2>{});
        first=true; cursor=0;
    }
    void process(float& l,float& r,const State& state,bool mono,bool bypass) {
        const auto input=dry[cursor];
        dry[cursor]={l,r};
        if(++cursor==dry.size()) cursor=0;
        const int n=voiceCount(state);
        auto slew=[&](float& g,float target) {
            g=first?target:g+std::clamp(target-g,-fade,fade);
        };
        slew(clean,n?0.f:1.f);
        float sumL=clean*input[0],sumR=clean*input[1],weight=clean;
        for(int i=0;i<4;++i) {
            auto& p=paths[i];
            const bool enabled=int(state.value[Mask])&(1<<i);
            slew(p.gain,enabled?1.f:0.f);
            State v=voiceFor(state,i);
            const float x=v.value[Pan];
            if(mono || n>1) v.value[Pan]=.5f;
            float a=l,b=r;
            // Keep history running even while muted, so enabling a path
            // never plays an old delay tail or starts with an empty tape.
            p.pitch.process(a,b,v);
            p.tape.process(a,b,x,n>1);
            p.tone.process(a,b,v);
            p.space.process(a,b,v);
            sumL+=p.gain*a; sumR+=p.gain*b; weight+=p.gain;
        }
        first=false;
        l=bypass?input[0]:sumL/weight;
        r=bypass?input[1]:sumR/weight;
    }
};
}
