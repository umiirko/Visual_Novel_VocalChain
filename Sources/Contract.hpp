#pragma once
#include <cstdint>
#include <cmath>
#include <algorithm>
#include <array>
namespace waifu {
enum Param : uint32_t { Hug, Time, Warmth, Place, Pan, Seconds, Stroke, Pin, Character, Language,
    DeessHz, PitchKey, PitchScale, PitchAmount, PitchSpeed, Mask, Bank, Count=Bank+40 };
constexpr Param localParams[]={Hug,Warmth,Pan,Stroke,Pin,DeessHz,PitchKey,PitchScale,PitchAmount,PitchSpeed};
constexpr unsigned slot(int c,unsigned id) {
    for(unsigned i=0;i<10;++i) if(localParams[i]==id) return Bank+10*c+i;
    return id;
}
constexpr unsigned baseParam(unsigned id) { return id<Bank?id:unsigned(localParams[(id-Bank)%10]); }
struct State {
    float value[Count]={0,12.f/23,0,0,.5f,2,0,0,0,0,6500,0,0,1,40,1};
    constexpr State() {
        for(int c=0;c<4;++c) for(auto id:localParams) value[slot(c,id)]=value[id];
    }
};
inline int voiceCount(const State& s) { return __builtin_popcount(unsigned(s.value[Mask])&15); }
inline State voiceFor(const State& s,int c) {
    State out=s;
    out.value[Character]=c;
    for(auto id:localParams) out.value[id]=s.value[slot(c,id)];
    return out;
}
inline int hourFor(float t) { return int(std::round(t*23)); }
struct Tone { double threshold, ratio, highShelfDb, tape, tube, deessDb, deessHz; double lowBellDb, midBellDb, lowCutOrder, lowQ, midQ, shelfSlope; };
Tone toneFor(const State&);
// Stable target weights; the audio path smooths the same targets over time.
inline std::array<double,3> cutWeights(double order) {
    const double third=std::clamp(1.-std::abs(order-3.),0.,1.);
    const double fourth=std::clamp(order-3.,0.,1.);
    return {1.-third-fourth,third,fourth};
}
class ToneDSP {
public:
    void prepare(double);
    void process(float& left, float& right, const State&);
private:
    void updateTargets(const State&);
    struct Coeff { double b0=1,b1=0,b2=0,a1=0,a2=0; };
    struct Filter { Coeff target, current; double z1[2]={}, z2[2]={}; } filters[4], cutFilters[3];
    struct Controls { double threshold=1, compression=0, tape=0, tube=0, deess=0, deessPole=0, cut3=0, cut4=0; } target, current;
    double sampleRate=48000, controlStep=1;
    double compAttack=1, compRelease=1, peakDecay=0, makeupRise=1, makeupFall=1, deessAttack=1, deessRelease=1;
    double envelope=0, inputPeak=0, compressedPeak=0, makeup=1, deessBand=0, deessFull=0;
    double deessLow[2]={}, deessDetectorLow[2]={}, cutFirst[2]={};
    float lastHug=-1,lastTime=-1,lastWarmth=-1,lastStroke=-1,lastDeessHz=-1;
    int lastCharacter=-1;
};
struct Space { double decay, mix, delayMs, feedback, wet; };
Space spaceFor(int, int character=0);
class SpaceDSP { public: void reset() noexcept; void prepare(double); void process(float& l,float& r,const State&); private: double sr=48000; struct Impl; Impl* p=nullptr; public: SpaceDSP(); ~SpaceDSP(); SpaceDSP(const SpaceDSP&)=delete; SpaceDSP& operator=(const SpaceDSP&)=delete; };
struct Game { State state; void hug(float); void time(float); void praise(); void calm(); void place(int); void pan(float); };
}
