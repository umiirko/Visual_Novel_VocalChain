#pragma once
#include "Contract.hpp"
#include <algorithm>
namespace waifu {
inline State initialState() {
    State s;
    s.value[Character]=3;
    s.value[Mask]=8;
    return s;
}
// Preserve left-to-right order when changing membership. All positions use the
// same normalized coordinate for the image and tape heads.
inline float separation(int n) { return n==2?.52f:n==3?.36f:.28f; }
inline void arrange(State& s,bool redistribute) {
    int mask=int(s.value[Mask]), order[4], n=0;
    for(int c=0;c<4;++c) if(mask&(1<<c)){
        int i=n++;
        while(i && s.value[slot(order[i-1],Pan)]>s.value[slot(c,Pan)]) {
            order[i]=order[i-1]; --i;
        }
        order[i]=c;
    }
    if(n && !(mask&(1<<int(s.value[Character])))) s.value[Character]=order[0];
    if(n<2) return;
    float lo=0;
    for(int i=0;i<n;++i) {
        auto& x=s.value[slot(order[i],Pan)];
        x=redistribute ? float(i)/(n-1) : std::clamp(x,lo,1.f-separation(n)*(n-i-1));
        lo=x+separation(n);
    }
}
inline void writeControl(State& s,unsigned id,float v) {
    auto& a=s.value;
    int c=int(a[Character]);
    if(id==Character) {
        // Legacy sessions used Character as a single-voice selector.
        if(voiceCount(s)==1) a[Mask]=1<<int(v);
        if(voiceCount(s)<2 || (int(a[Mask])&(1<<int(v)))) a[Character]=v;
    } else if(id==Mask) {
        if(a[Mask]!=v) { a[Mask]=v; arrange(s,true); }
    } else {
        if(id>=Bank) c=(id-Bank)/10;
        const unsigned key=slot(c,baseParam(id));
        if(baseParam(id)==Pan && voiceCount(s)>1 && (int(a[Mask])&(1<<c))) {
            const float start=a[key];
            const int direction=v>start?1:-1;
            for(int k=0;k<3;++k) {
                int next=-1;
                for(int j=0;j<4;++j) if(j!=c && (int(a[Mask])&(1<<j))) {
                    const float d=(a[slot(j,Pan)]-a[key])*direction;
                    if(d>0 && (next<0 || d<(a[slot(next,Pan)]-a[key])*direction)) next=j;
                }
                if(next<0 || (a[slot(next,Pan)]-v)*direction>=separation(voiceCount(s))) break;
                std::swap(a[key],a[slot(next,Pan)]);
                if((v-a[key])*direction<=0) return;
            }
        }
        a[key]=v;
    }
}
inline void focus(State& s) {
    for(auto id:localParams) s.value[id]=s.value[slot(int(s.value[Character]),id)];
}
}
