#import "Art.h"
#import "Sky.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <memory>
#include <type_traits>

namespace {
constexpr int sceneWidth = 640;
constexpr int sceneHeight = 300;
constexpr int places = 7;
constexpr int poses = 6;

struct ReleaseImage {
    void operator()(CGImageRef image) const { CGImageRelease(image); }
};
struct ReleaseContext {
    void operator()(CGContextRef context) const { CGContextRelease(context); }
};
using Image = std::unique_ptr<std::remove_pointer_t<CGImageRef>, ReleaseImage>;
using Context = std::unique_ptr<std::remove_pointer_t<CGContextRef>, ReleaseContext>;

Context raster(size_t width, size_t height, bool transparent) {
    CGColorSpaceRef color = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!color) return {};
    Context context(CGBitmapContextCreate(nullptr, width, height, 8, width * 4, color,
        kCGBitmapByteOrder32Big | (transparent ? kCGImageAlphaPremultipliedLast : kCGImageAlphaNoneSkipLast)));
    CGColorSpaceRelease(color);
    return context;
}

Image loadSheet(NSString* name) {
    Class factory = NSClassFromString(@"WAViewFactory");
    NSBundle* bundle = factory ? [NSBundle bundleForClass:factory] : NSBundle.mainBundle;
    NSURL* url = [bundle URLForResource:name withExtension:@"png"];
    NSData* data = url ? [NSData dataWithContentsOfURL:url] : nil;
    NSBitmapImageRep* representation = data ? [[NSBitmapImageRep alloc] initWithData:data] : nil;
    CGImageRef image = representation.CGImage;
    return Image(image ? CGImageRetain(image) : nullptr);
}

CGRect sheetCell(CGImageRef sheet, int index, int columns, int rows) {
    const int width = static_cast<int>(CGImageGetWidth(sheet));
    const int height = static_cast<int>(CGImageGetHeight(sheet));
    const int column = index % columns;
    const int row = index / columns;
    const int x = column * width / columns;
    const int y = row * height / rows;
    return CGRectMake(x, y, (column + 1) * width / columns - x, (row + 1) * height / rows - y);
}

CGRect portraitBounds(CGImageRef tile) {
    const size_t width = CGImageGetWidth(tile);
    const size_t height = CGImageGetHeight(tile);
    auto pixels = raster(width, height, true);
    if (!pixels) return CGRectMake(0, 0, width, height);
    CGContextDrawImage(pixels.get(), CGRectMake(0, 0, width, height), tile);
    const auto* rgba = static_cast<const uint8_t*>(CGBitmapContextGetData(pixels.get()));
    size_t left = width, right = 0, top = height, bottom = 0;
    for (size_t y = 0; y < height; ++y) {
        for (size_t x = 0; x < width; ++x) {
            if (rgba[(y * width + x) * 4 + 3] < 24) continue;
            left = std::min(left, x);
            right = std::max(right, x + 1);
            top = std::min(top, y);
            bottom = std::max(bottom, y + 1);
        }
    }
    if (left >= right || top >= bottom) return CGRectMake(0, 0, width, height);
    left = left > 2 ? left - 2 : 0;
    top = top > 2 ? top - 2 : 0;
    right = std::min(width, right + 2);
    bottom = std::min(height, bottom + 2);
    return CGRectMake(left, top, right - left, bottom - top);
}

struct WarmLight { float x, y, width, height, strength; };
constexpr WarmLight lightByPlace[places] = {
    {0.24f, 0.48f, 0.39f, 0.25f, 0.66f},
    {0.80f, 0.43f, 0.28f, 0.30f, 0.43f},
    {0.75f, 0.62f, 0.32f, 0.30f, 0.83f},
    {0.18f, 0.75f, 0.32f, 0.27f, 0.12f},
    {0.80f, 0.27f, 0.30f, 0.25f, 0.15f},
    {0.48f, 0.68f, 0.45f, 0.32f, 0.67f},
    {0.49f, 0.49f, 0.46f, 0.28f, 0.57f},
};

Image nightImage(CGImageRef original, int place, bool portrait) {
    const size_t width = CGImageGetWidth(original);
    const size_t height = CGImageGetHeight(original);
    auto pixels = raster(width, height, portrait);
    if (!pixels) return {};
    CGContextDrawImage(pixels.get(), CGRectMake(0, 0, width, height), original);
    auto* rgba = static_cast<uint8_t*>(CGBitmapContextGetData(pixels.get()));
    const WarmLight warm = lightByPlace[place];
    for (size_t y = 0; y < height; ++y) {
        const float dy = (static_cast<float>(y) / height - warm.y) / warm.height;
        for (size_t x = 0; x < width; ++x) {
            auto* pixel = rgba + (y * width + x) * 4;
            const float alpha = portrait ? pixel[3] / 255.0f : 1.0f;
            const float luma = 0.213f * pixel[0] + 0.715f * pixel[1] + 0.072f * pixel[2];
            const float dx = (static_cast<float>(x) / width - warm.x) / warm.width;
            const float light = portrait ? 0.30f : warm.strength / (1.0f + 4.0f * (dx * dx + dy * dy));
            const float base = portrait ? 0.75f : 0.48f;
            const float r = pixel[0] * (base - 0.15f + light * 0.46f) + luma * 0.042f + 8 * alpha;
            const float g = pixel[1] * (base - 0.045f + light * 0.28f) + luma * 0.045f + 5 * alpha;
            const float b = pixel[2] * (base + 0.14f + light * 0.03f) + luma * 0.095f + 18 * alpha;
            pixel[0] = static_cast<uint8_t>(std::clamp(r, 0.0f, alpha * 255.0f));
            pixel[1] = static_cast<uint8_t>(std::clamp(g, 0.0f, alpha * 255.0f));
            pixel[2] = static_cast<uint8_t>(std::clamp(b, 0.0f, alpha * 255.0f));
        }
    }
    return Image(CGBitmapContextCreateImage(pixels.get()));
}

struct LightingPair {
    Image day;
    Image night;
    float width() const { return day ? static_cast<float>(CGImageGetWidth(day.get())) : 0; }
    float height() const { return day ? static_cast<float>(CGImageGetHeight(day.get())) : 0; }
};

struct Eyes { CGPoint near, far; };

// Coordinates are relative to one uncropped cell of Portraits.png.
constexpr std::array<Eyes, 4> portraitEyes{{
    {{0.497, 0.314}, {0.641, 0.283}},
    {{0.497, 0.312}, {0.644, 0.286}},
    {{0.501, 0.321}, {0.637, 0.284}},
    {{0.458, 0.316}, {0.632, 0.284}},
}};

// Motion.png, left-facing frames first, then right-facing frames.
constexpr std::array<Eyes, 6> walkingEyes{{
    {{0.389, 0.294}, {0.505, 0.281}},
    {{0.330, 0.288}, {0.454, 0.283}},
    {{0.334, 0.295}, {0.430, 0.284}},
    {{0.566, 0.307}, {0.676, 0.274}},
    {{0.564, 0.302}, {0.676, 0.272}},
    {{0.572, 0.305}, {0.701, 0.279}},
}};

CGPoint eyeCenter(Eyes eyes, CGRect cell, CGRect crop) {
    return CGPointMake((eyes.near.x + eyes.far.x) * 0.5 * cell.size.width - crop.origin.x,
                       (eyes.near.y + eyes.far.y) * 0.5 * cell.size.height - crop.origin.y);
}

Image blinkingPortrait(CGImageRef open, CGRect crop, CGImageRef closed, size_t expression) {
    const size_t width = CGImageGetWidth(open);
    const size_t height = CGImageGetHeight(open);
    const size_t cellWidth = CGImageGetWidth(closed);
    const size_t cellHeight = CGImageGetHeight(closed);
    auto target = raster(width, height, true);
    auto source = raster(cellWidth, cellHeight, true);
    if (!target || !source) return {};
    CGContextDrawImage(target.get(), CGRectMake(0, 0, width, height), open);
    CGContextDrawImage(source.get(), CGRectMake(0, 0, cellWidth, cellHeight), closed);
    auto* destination = static_cast<uint8_t*>(CGBitmapContextGetData(target.get()));
    const auto* origin = static_cast<const uint8_t*>(CGBitmapContextGetData(source.get()));
    const auto [fromNear, fromFar] = portraitEyes.back();
    const auto [toNear, toFar] = portraitEyes[expression];
    const std::array<CGPoint, 2> from{fromNear, fromFar};
    const std::array<CGPoint, 2> to{toNear, toFar};
    const int radiusX = std::max(1, static_cast<int>(std::round(cellWidth * 0.050)));
    const int radiusY = std::max(1, static_cast<int>(std::round(cellHeight * 0.038)));
    for (size_t eye = 0; eye < from.size(); ++eye) {
        const int xCenter = static_cast<int>(std::round(to[eye].x * cellWidth - crop.origin.x));
        const int yCenter = static_cast<int>(std::round(to[eye].y * cellHeight - crop.origin.y));
        const int sourceX = static_cast<int>(std::round(from[eye].x * cellWidth));
        const int sourceY = static_cast<int>(std::round(from[eye].y * cellHeight));
        for (int y = -radiusY; y <= radiusY; ++y) {
            for (int x = -radiusX; x <= radiusX; ++x) {
                const double nx = static_cast<double>(x) / radiusX;
                const double ny = static_cast<double>(y) / radiusY;
                const double coverage = std::clamp((1.0 - nx * nx - ny * ny) * 3.0, 0.0, 1.0);
                const size_t tx = xCenter + x, ty = yCenter + y;
                const size_t sx = sourceX + x, sy = sourceY + y;
                if (coverage == 0 || tx >= width || ty >= height || sx >= cellWidth || sy >= cellHeight) continue;
                auto* a = destination + (ty * width + tx) * 4;
                const auto* b = origin + (sy * cellWidth + sx) * 4;
                if (a[3] < 200 || b[3] < 200) continue;
                for (int channel = 0; channel < 3; ++channel) {
                    a[channel] = static_cast<uint8_t>(std::round(a[channel] * (1.0 - coverage) +
                                                                  (b[channel] * double(a[3]) / b[3]) * coverage));
                }
            }
        }
    }
    return Image(CGBitmapContextCreateImage(target.get()));
}

Image flushedStep(CGImageRef neutral, Eyes eyes, CGRect cell, CGRect crop, float strength) {
    const size_t width = CGImageGetWidth(neutral);
    const size_t height = CGImageGetHeight(neutral);
    auto surface = raster(width, height, true);
    if (!surface) return {};
    CGContextDrawImage(surface.get(), CGRectMake(0, 0, width, height), neutral);
    auto* rgba = static_cast<uint8_t*>(CGBitmapContextGetData(surface.get()));
    for (const CGPoint eye : {eyes.near, eyes.far}) {
        const int x = std::lround(eye.x * cell.size.width - crop.origin.x);
        const int y = std::lround((eye.y + 0.039) * cell.size.height - crop.origin.y);
        const int rx = std::max(1, static_cast<int>(std::lround(cell.size.width * 0.044)));
        const int ry = std::max(1, static_cast<int>(std::lround(cell.size.height * 0.031)));
        for (int dy = -ry; dy <= ry; ++dy) {
            for (int dx = -rx; dx <= rx; ++dx) {
                const size_t px = x + dx, py = y + dy;
                if (px >= width || py >= height) continue;
                const float nx = static_cast<float>(dx) / rx;
                const float ny = static_cast<float>(dy) / ry;
                const float mask = std::max(0.0f, 1 - nx * nx - ny * ny);
                auto* pixel = rgba + (py * width + px) * 4;
                if (pixel[3] < 200 || pixel[0] <= 145 || pixel[1] < pixel[2]) continue;
                const float mix = strength * mask * mask;
                pixel[0] = static_cast<uint8_t>(std::lround(pixel[0] + (245 * (pixel[3]/255.0f) - pixel[0]) * mix));
                pixel[1] = static_cast<uint8_t>(std::lround(pixel[1] + (100 * (pixel[3]/255.0f) - pixel[1]) * mix));
                pixel[2] = static_cast<uint8_t>(std::lround(pixel[2] + (121 * (pixel[3]/255.0f) - pixel[2]) * mix));
            }
        }
    }
    return Image(CGBitmapContextCreateImage(surface.get()));
}

struct WalkFrame {
    std::array<LightingPair, 3> expressions;
    CGPoint eyes{};
};

struct Artwork {

    std::array<LightingPair, poses> portraits;
    std::array<LightingPair, 3> blinks;
    std::array<CGPoint, 3> standingEyes;
    std::array<WalkFrame, 6> steps;
    float portraitScale = 1;
    float maximumPortraitWidth = 0;

    Artwork() {
        const Image portraitsSheet = loadSheet(@"Portraits");
        if (!portraitsSheet) return;
        const Image closed(CGImageCreateWithImageInRect(portraitsSheet.get(),
                                                       sheetCell(portraitsSheet.get(), 3, 3, 2)));
        float tallest = 1;
        for (int i = 0; i < poses; ++i) {
            if (i == 3) continue;
            const CGRect cell = sheetCell(portraitsSheet.get(), i, 3, 2);
            const Image tile(CGImageCreateWithImageInRect(portraitsSheet.get(), cell));
            if (!tile) continue;
            auto& pair = portraits[i];
            const CGRect crop = portraitBounds(tile.get());
            pair.day.reset(CGImageCreateWithImageInRect(tile.get(), crop));
            if (pair.day) pair.night = nightImage(pair.day.get(), 0, true);
            if (i < static_cast<int>(blinks.size()) && pair.day && closed) {
                standingEyes[i] = eyeCenter(portraitEyes[i], cell, crop);
                auto& blink = blinks[i];
                blink.day = blinkingPortrait(pair.day.get(), crop, closed.get(), i);
                if (blink.day) blink.night = nightImage(blink.day.get(), 0, true);
            }
            tallest = std::max(tallest, pair.height());
            maximumPortraitWidth = std::max(maximumPortraitWidth, pair.width());
        }
        portraitScale = std::min(290.0f / tallest, 500.0f / std::max(1.0f, maximumPortraitWidth));
        maximumPortraitWidth *= portraitScale;

        const Image motionSheet = loadSheet(@"Motion");
        if (!motionSheet) return;
        for (size_t i = 0; i < steps.size(); ++i) {
            const CGRect cell = sheetCell(motionSheet.get(), i, 3, 2);
            const Image tile(CGImageCreateWithImageInRect(motionSheet.get(), cell));
            if (!tile) continue;
            auto& frame = steps[i];
            const CGRect crop = portraitBounds(tile.get());
            frame.eyes = eyeCenter(walkingEyes[i], cell, crop);
            auto& neutral = frame.expressions[0].day;
            neutral.reset(CGImageCreateWithImageInRect(tile.get(), crop));
            if (!neutral) continue;
            frame.expressions[1].day = flushedStep(neutral.get(), walkingEyes[i], cell, crop, 0.42f);
            frame.expressions[2].day = flushedStep(neutral.get(), walkingEyes[i], cell, crop, 0.75f);
            for (auto& pair : frame.expressions) {
                if (pair.day) pair.night = nightImage(pair.day.get(), 0, true);
            }
        }
    }
};

void drawLighting(CGContextRef context, const LightingPair& pair, CGRect rect, float day, bool portrait) {
    if (!pair.day) return;
    if (!pair.night || day >= 1) {
        CGContextDrawImage(context, rect, pair.day.get());
        return;
    }
    if (day <= 0) {
        CGContextDrawImage(context, rect, pair.night.get());
        return;
    }

    CGContextSaveGState(context);
    if (portrait) {
        CGContextBeginTransparencyLayer(context, nullptr);
        CGContextSetBlendMode(context, kCGBlendModePlusLighter);
        CGContextSetAlpha(context, 1 - day);
    }
    CGContextDrawImage(context, rect, pair.night.get());
    CGContextSetAlpha(context, day);
    CGContextDrawImage(context, rect, pair.day.get());
    if (portrait) CGContextEndTransparencyLayer(context);
    CGContextRestoreGState(context);
}

float unitValue(float value, float fallback) {
    return std::isfinite(value) ? std::clamp(value, 0.0f, 1.0f) : fallback;
}

int poseFor(float warmth, float hug) {
    if (hug >= 0.75f) return 5;
    if (hug >= 0.25f) return 4;
    if (warmth >= 0.66f) return 2;
    if (warmth >= 0.20f) return 1;
    return 0;
}
// Shared only by AppKit views. Four frames cover nearby clock steps and multiple editors.
void drawBackdrop(CGContextRef context, int place, int hour) {
    struct Entry { int key = -1; Image frame; };
    static std::array<Entry, 4> frames;
    static size_t next = 0;
    static const Image sheet = loadSheet(@"Scenes");
    const int key = place * 24 + hour;
    const CGRect bounds = CGRectMake(0, 0, sceneWidth, sceneHeight);
    for (const auto& entry : frames) {
        if (entry.key == key) {
            CGContextDrawImage(context, bounds, entry.frame.get());
            return;
        }
    }
    Image result(WACreateSky(sheet.get(), place, hour));
    if (!result) return;
    CGContextDrawImage(context, bounds, result.get());
    frames[next] = {key, std::move(result)};
    next = (next + 1) % frames.size();
}

struct Cast {
    std::array<LightingPair,12> cells;
    explicit Cast(NSString* name) {
        const Image sheet = loadSheet(name);
        if (!sheet) return;
        const bool garnet = [name isEqual:@"Yandere"];
        for (int i=0; i<12; ++i) {
            auto cell = sheetCell(sheet.get(), i, 3, 4);
            // Omit the sheet's narrow separator lines and transparent edge fringe.
            const int margin = [name isEqual:@"Yandere"] ? 6 : 3;
            cell = CGRectInset(cell, margin, margin);
            Image tile(CGImageCreateWithImageInRect(sheet.get(), cell));
            if (!tile) continue;
            auto ctx = raster(cell.size.width,cell.size.height,true);
            if (!ctx) continue;
            CGContextDrawImage(ctx.get(), CGRectMake(0,0,cell.size.width,cell.size.height),tile.get());
            auto* bytes = static_cast<uint8_t*>(CGBitmapContextGetData(ctx.get()));
            for (int y=0;y<int(cell.size.height);y++) for (int x=0;x<int(cell.size.width);x++) {
                auto* px = bytes + 4*(y*int(cell.size.width)+x);
                if (px[3]<115) { std::fill_n(px,4,0); continue; }
                // Garnet iris highlights stay red even under blue moonlight.
                if (garnet && y>cell.size.height*.26 && y<cell.size.height*.40 &&
                    px[0]>px[1]*1.7 && px[0]>px[2]*1.18 && px[1]<85) {
                    px[0]=std::min<int>(px[3], int(px[0]*1.45));
                }
            }
            cells[i].day.reset(CGBitmapContextCreateImage(ctx.get()));
            if (cells[i].day) cells[i].night=nightImage(cells[i].day.get(),0,true);
        }
    }
};

const Cast& castFor(int character) {
    if (character==0) { static const Cast orange(@"Tsundere"); return orange; }
    if (character==1) { static const Cast silver(@"Kuudere"); return silver; }
    static const Cast black(@"Yandere"); return black;
}

void hairClip(CGContextRef context, int x, int y) {
    static const char* pixels[] = {
        "   .       .     ", "  .*.     .*.    ", "..***.....***..  ",
        ".**#*******#**.  ", "..***.....***..  ", "  .*.     .*.    ", "   .       .     "};
    for(int j=0;j<7;++j) for(int i=0;pixels[j][i];++i) {
        const char c=pixels[j][i];
        if (c==' ') continue;
        if(c=='.') CGContextSetRGBFillColor(context,.25,.10,.24,1);
        else if(c=='#') CGContextSetRGBFillColor(context,1,1,.92,1);
        else CGContextSetRGBFillColor(context,1,.79,.23,1);
        CGContextFillRect(context,CGRectMake(x+2*i,y-2*j,2,2));
    }
}

void drawCast(CGContextRef context,int character,int pose,float pan,float motion,
              float day,float idle,bool blink,bool pin) {
    const Cast& person=castFor(character);
    const bool moving=pose<3 && std::abs(motion)>.001f;
    int index = pose;
    if (moving) {
        constexpr int steps[]={0,1,2,1};
        const int stride=int((motion<0?1-pan:pan)*260/32);
        index=(motion<0?6:9)+steps[stride%4];
    } else if (pose<3 && blink) index=3;
    const auto& frame=person.cells[index];
    constexpr int size=296;
    const int offset=moving ? (index%3==1 ? 2:0) : int(std::round(2*idle));
    int center=std::lround(190+260*pan);
    if (moving) center+=motion<0?25:-25;
    const int left=center-size/2;
    const int bottom=-9+offset;
    drawLighting(context,frame,CGRectMake(left,bottom,size,size),day,true);
    if (pin) {
        const int anchor=moving ? (motion<0?-5:-34) : (character==0?42:34);
        hairClip(context,center+anchor, bottom+size-(character==1?61:52));
    }
}
} // namespace

static NSImage* sceneImpl(int place, float time, float warmth, float hug, float pan,
                 float motion, float idle, bool blink, int character, bool pin,
                 const float* warms, const float* hugs, const float* pans, const bool* pins, const int* people, int count,unsigned blinkMask=0) {
    static const Artwork art;
    auto surface = raster(sceneWidth, sceneHeight, false);
    if (!surface) return nil;
    CGContextRef context = surface.get();
    CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGContextSetRGBFillColor(context, 0.13, 0.10, 0.19, 1);
    CGContextFillRect(context, CGRectMake(0, 0, sceneWidth, sceneHeight));

    const int hour=std::lround(unitValue(time,0.5f)*23);
    const float day=std::clamp(.5f+.7f*std::cos((hour-12)*3.14159265f/12),0.f,1.f);
    drawBackdrop(context,std::clamp(place,0,places-1),hour);
    const int n = people ? count : 1;
    for (int i=0; i<n; ++i) {
    if (people) { character=people[i]; blink=(blinkMask&(1u<<character))!=0; warmth=warms[i]; hug=hugs[i]; pan=pans[i]; pin=pins[i]; motion=0; }
    CGContextSaveGState(context);
    if (people && count > 1) {
        const float scale=WACastScale(count);
        CGContextTranslateCTM(context,std::round(WACastX(count,pan)-scale*320),0);
        CGContextScaleCTM(context,scale,scale);
        pan=.5f;
    }
    const int pose=poseFor(unitValue(warmth,0),unitValue(hug,0));
    if (character>=0 && character<3) {
        drawCast(context,character,pose,unitValue(pan,.5f),motion,day,idle,blink,pin);
    } else {
    const LightingPair* portrait = art.portraits[pose].day ? &art.portraits[pose] : &art.portraits[0];
    const float inset = 46 + art.maximumPortraitWidth / 2;
    const float travel = unitValue(pan, 0.5f) * (sceneWidth - 2 * inset);
    const float center = inset + travel;
    const float scale = art.portraitScale;
    float left = center - portrait->width() * scale / 2;
    float bottom = -6;
    float lift = unitValue(idle, 0) * 2;

    if (pose < 3 && std::isfinite(motion) && std::abs(motion) > 0.001f) {
        constexpr std::array<int, 4> cycle{0, 1, 2, 1};
        constexpr float stridePixels = 28;
        const int stride = static_cast<int>((motion < 0 ? sceneWidth - 2 * inset - travel : travel) / stridePixels);
        const int step = cycle[stride % cycle.size()];
        const WalkFrame& walking = art.steps[(motion < 0 ? 0 : 3) + step];
        if (walking.expressions[0].day) {
            const auto& expression = walking.expressions[pose];
            const LightingPair& next = expression.day ? expression : walking.expressions[0];
            left += (art.standingEyes[pose].x - walking.eyes.x) * scale;
            bottom += ((portrait->height() - art.standingEyes[pose].y) -
                       (next.height() - walking.eyes.y)) * scale;
            portrait = &next;
        }
        lift = step == 1 ? 1 : 0;
    } else if (blink && pose < 3 && art.blinks[pose].day) {
        portrait = &art.blinks[pose];
    }

    const float width = std::round(portrait->width() * scale);
    const float height = std::round(portrait->height() * scale);
    const CGRect rect = CGRectMake(std::clamp(std::round(left), 0.0f, std::max(0.0f, sceneWidth - width)),
                                   std::min(-3.0f, std::round(bottom + lift)), width, height);
    drawLighting(context, *portrait, rect, day, true);

    if (pin) hairClip(context,int(center)-42, int(rect.origin.y+height)-52);
    }
    CGContextRestoreGState(context);
    }
    const Image frame(CGBitmapContextCreateImage(context));
    if (!frame) return nil;
    NSImage* image = [[NSImage alloc] initWithSize:NSMakeSize(sceneWidth, sceneHeight)];
    [image addRepresentation:[[NSBitmapImageRep alloc] initWithCGImage:frame.get()]];
    return image;
}

NSImage* WAScene(int place, float time, float warmth, float hug, float pan,
                 float motion, float idle, bool blink, int character, bool pin) {
    return sceneImpl(place,time,warmth,hug,pan,motion,idle,blink,character,pin,nullptr,nullptr,nullptr,nullptr,nullptr,0);
}
NSImage* WAMultiScene(int place, float time, const float* warmth, const float* hug,
                      const float* pan, const bool* pin, const int* characters, int count,
                      float idle, unsigned blinkMask) {
    return sceneImpl(place,time,0,0,.5f,0,idle,false,0,false,warmth,hug,pan,pin,characters,count,blinkMask);
}
