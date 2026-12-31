#import "PixelFont.h"
#include <algorithm>
#include <cstdint>
#include <unordered_map>
#include <vector>
#include <string>
#include <sstream>

namespace {
struct Glyph { int advance=12,w=0,h=0,x=0,y=0; std::vector<uint16_t> rows; };
using Font = std::unordered_map<uint32_t,Glyph>;

Font loadFont(NSString *name) {
    NSBundle *bundle=[NSBundle bundleWithIdentifier:@"audio.waifu.effect"] ?: NSBundle.mainBundle;
    NSString *path=[bundle pathForResource:name ofType:@"bdf"];
    if (!path) path=[bundle pathForResource:name ofType:@"bdf" inDirectory:@"Fonts"];
    if (!path) path=[NSBundle.mainBundle pathForResource:name ofType:@"bdf" inDirectory:@"Fonts"];
    NSString *data=path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] : nil;
    Font result; if (!data) return result;
    std::istringstream input(data.UTF8String); std::string line;
    int code=-1; Glyph g; bool bitmap=false;
    while (std::getline(input,line)) {
        std::istringstream fields(line); std::string key; fields>>key;
        if (key=="STARTCHAR") {g=Glyph{};code=-1;bitmap=false;}
        else if (key=="ENCODING") fields>>code;
        else if (key=="DWIDTH") fields>>g.advance;
        else if (key=="BBX") fields>>g.w>>g.h>>g.x>>g.y;
        else if (key=="BITMAP") bitmap=true;
        else if (key=="ENDCHAR") {if(code>=0) result[(uint32_t)code]=std::move(g); bitmap=false;}
        else if (bitmap && !line.empty()) {unsigned long value=strtoul(line.c_str(),nullptr,16); int bits=(int)line.length()*4; g.rows.push_back((uint16_t)(bits>16 ? value>>(bits-16) : value<<(16-bits)));}
    }
    return result;
}
const Font& font(int language) {
    static Font ko=loadFont(@"WaifuPixel-ko");
    static Font ja=loadFont(@"WaifuPixel-ja");
    return language==1 ? ja : ko;
}
std::vector<uint32_t> scalars(NSString *text) {
    NSData *data=[text dataUsingEncoding:NSUTF32LittleEndianStringEncoding];
    const uint8_t *b=(const uint8_t*)data.bytes; std::vector<uint32_t> out;
    for (NSUInteger i=0;i+3<data.length;i+=4) out.push_back((uint32_t)b[i]|((uint32_t)b[i+1]<<8)|((uint32_t)b[i+2]<<16)|((uint32_t)b[i+3]<<24));
    return out;
}
const Glyph* glyph(const Font& f,uint32_t c) {
    if(c==0x00a0) c=' ';
    auto it=f.find(c); if(it==f.end()) it=f.find(65534);
    return it==f.end()?nullptr:&it->second;
}
}
NSSize WAPixelFontMeasure(NSString *text,int language) {
    const auto& f=font(language); int width=0,maxWidth=0,lines=1;
    for(uint32_t c:scalars(text ?: @"")) {if(c=='\n'){maxWidth=std::max(maxWidth,width);width=0;++lines;continue;} auto g=glyph(f,c); if(g)width+=g->advance;}
    return NSMakeSize(std::max(maxWidth,width),lines*16);
}
BOOL WAPixelFontContains(NSString *text,int language) {
    const auto& f=font(language); if(f.empty()) return NO;
    for(uint32_t c:scalars(text ?: @"")) if(c!='\n' && f.find(c==0x00a0 ? ' ' : c)==f.end()) return NO;
    return YES;
}
void WAPixelFontDraw(NSString *text,NSRect rect,NSColor *color,int language,BOOL wraps) {
    const auto& f=font(language); if(f.empty() || !text.length || rect.size.width<1 || rect.size.height<1)return;
    [NSGraphicsContext saveGraphicsState]; NSRectClip(rect); [color setFill];
    NSBezierPath *path=[NSBezierPath bezierPath];
    const CGFloat originX=ceil(rect.origin.x), originY=ceil(rect.origin.y);
    CGFloat x=originX,y=originY;
    const BOOL flipped=NSGraphicsContext.currentContext.isFlipped;
    auto chars=scalars(text);
    auto word=[](uint32_t c) { return (c>='A' && c<='Z') || (c>='a' && c<='z') || (c>='0' && c<='9') || c==0x00a0; };
    for(size_t i=0;i<chars.size();++i) {
        uint32_t c=chars[i];
        if(c=='\n'){x=originX;y+=16;continue;}
        auto g=glyph(f,c); if(!g)continue;
        if(wraps && word(c) && (i==0 || !word(chars[i-1]))) {
            CGFloat width=0;
            for(size_t j=i;j<chars.size() && word(chars[j]);++j) {
                if(auto next=glyph(f,chars[j])) width+=next->advance;
            }
            if(x>originX && x+width>NSMaxX(rect)) {x=originX;y+=16;}
        }
        if(wraps && x>originX && x+g->advance>NSMaxX(rect)){x=originX;y+=16;}
        if(wraps && c==' ' && x==originX)continue;
        if(y+14>NSMaxY(rect))break;
        for(int row=0;row<g->h && row<(int)g->rows.size();++row)
            for(int col=0;col<g->w && col<16;++col) if(g->rows[row] & (uint16_t)(0x8000u>>col)) {
                CGFloat py=y+13-g->y-g->h+row;
                if(!flipped) py=NSMaxY(rect)-1-(py-rect.origin.y);
                [path appendBezierPathWithRect:NSMakeRect(x+g->x+col,py,1,1)];
            }
        x+=g->advance;
    }
    [path fill]; [NSGraphicsContext restoreGraphicsState];
}
