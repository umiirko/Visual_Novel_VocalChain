#pragma once
#include <cstdint>
#include <cmath>
namespace waifu {
enum Param : uint32_t { Hug, Time, Warmth, Place, Pan, Seconds, Stroke, Pin, Character, Language, Count };
// Time = hour / 23. Place 0..6, Seconds 1..10, Character 0..3, Language 0..2.
struct State { float value[Count] = {0, 12.f/23, 0, 0, 0.5f, 2, 0, 0, 0, 0}; };
inline int hourFor(float t) { return int(std::round(t*23)); }
struct Tone { double threshold, ratio, highShelfDb, tape, tube, deessDb, deessHz; };
Tone toneFor(const State&);
class ToneDSP {
public:
    void prepare(double);
    void process(float& left, float& right, const State&);

private:
    void updateTargets(const State&);

    struct Controls {
        double threshold = 1, compression = 0, shelf = 1, tape = 0, tube = 0;
        double deess = 0, deessPole = 0;
    } target, current;
    double sampleRate = 48000, controlStep = 1, shelfStep = 1;
    double compAttack = 1, compRelease = 1, peakDecay = 0;
    double makeupRise = 1, makeupFall = 1, deessAttack = 1, deessRelease = 1;
    double envelope = 0, inputPeak = 0, compressedPeak = 0, makeup = 1;
    double deessBand = 0, deessFull = 0;
    double shelfLow[2] = {}, deessLow[2] = {}, deessDetectorLow[2] = {};
    float lastHug = -1, lastTime = -1, lastWarmth = -1, lastStroke = -1;
    int lastCharacter = -1;
};
struct Space { double decay, mix, delayMs, feedback, wet; };
Space spaceFor(int, int character=0);
class SpaceDSP { public: void reset() noexcept; void prepare(double); void process(float& l,float& r,const State&); private: double sr=48000; struct Impl; Impl* p=nullptr; public: SpaceDSP(); ~SpaceDSP(); SpaceDSP(const SpaceDSP&)=delete; SpaceDSP& operator=(const SpaceDSP&)=delete; };
struct Game { State state; void hug(float); void time(float); void praise(); void calm(); void place(int); void pan(float); };
}
