#include "../Sources/ADT.hpp"
#include "Check.hpp"
#include <cmath>
#include <cstdio>
using namespace waifu;

// Independent transcription of Tapes Two Engine.hpp motion, used as oracle.
struct ReferenceNoise {
    uint32_t seed=1; double x=1,a=0,b=0;
    double next(double step) {
        if(x>=1) { x-=1; a=b; seed^=seed<<13; seed^=seed>>17; seed^=seed<<5; b=seed/2147483648.-1; }
        double t=x; x+=step; return a+(b-a)*t*t*(3-2*t);
    }
};
struct ReferenceMotion {
    ReferenceNoise slow,fast,level,contact;
    double pos=0,velocity=0,db=0,gain=1;
    void init(int d) {
        uint32_t seed=d?0xc385a12u:0x7837549au;
        slow.seed=seed;fast.seed=seed^0x2fef4581;level.seed=seed^0xaca8775;contact.seed=seed^0x4578222;
    }
    void tick(double dt,int d,double pitch,double amount) {
        double raw=.0042*slow.next((d?3.7:3.1)*dt)+.0024*fast.next((d?26:34)*dt);
        velocity=pitch*raw-4*pos; pos+=dt*velocity;
        db=amount*(1.05*level.next((d?5.:4.3)*dt)+.32*contact.next(21*dt));
        gain=std::exp(.11512925465*db);
    }
};
void compareOriginalTransport() {
    for(int d=0; d<2; ++d) {
        ADTMotion actual; actual.init(d); ReferenceMotion reference; reference.init(d);
        double peak=0;
        for(int i=0;i<480000;++i) {
            actual.tick(1./48000,d,.22,.15); reference.tick(1./48000,d,.22,.15);
            CHECK(actual.pos == reference.pos && actual.gain == reference.gain);
            peak=std::max(peak,std::abs(actual.pos));
        }
        CHECK(peak>0 && peak<.00165);
        std::printf("deck %d: reference matched 480000 frames; peak displacement %.6f ms\n",d,peak*1000);
    }
}

int main() {
    compareOriginalTransport();
    ADT moving; moving.prepare(48000,2);
    float last=0, step=0;
    for(int i=0;i<96000;++i) {
        float l=float(.4*std::sin(6.283185307179586*440*i/48000)),r=l;
        moving.process(l,r,float((i/2500)%2),i%12000<8400);
        if(i>3000) step=std::max(step,std::abs(l-last));
        CHECK(l==r && std::isfinite(l)); last=l;
    }
    CHECK(step<.03f);
    std::printf("ADT 위치·인원 전환 최대 샘플 변화 %.6f\n",step);
    for (int sr : {44100, 48000, 96000, 192000}) {
        ADT path;
        path.prepare(sr, 0);
        const int latency = path.latency();
        CHECK(latency == ADT::latencyForRate(sr));
        for (int i=0; i<latency+10; ++i) {
            float l = i==0 ? 1.f : 0.f, r = -l;
            path.process(l,r,.5f,false);
            CHECK(l == (i==latency ? 1.f : 0.f));
            CHECK(r == -l);
        }
        int arrival[3]{};
        for (int n=0;n<3;++n) {
            path.reset();
            const float pos = .5f*n;
            for (int i=0;i<sr;++i) { float l=0,r=0; path.process(l,r,pos,true); }
            float peak=0;
            for (int i=0;i<int(sr*.04);++i) {
                float l=i==0 ? 1.f : 0.f, r=-l;
                path.process(l,r,pos,true);
                CHECK(std::isfinite(l) && r == -l);
                if (std::abs(l)>peak) {peak=std::abs(l); arrival[n]=i;}
            }
            CHECK(peak > .45f);
        }
        CHECK(arrival[0] < arrival[1] && arrival[1] < arrival[2]);
        CHECK(std::abs((arrival[2]-arrival[0])/double(sr)-.024)<.001);
        std::printf("%d Hz: latency %d, positions %d %d %d\n",sr,latency,arrival[0],arrival[1],arrival[2]);
    }
}
