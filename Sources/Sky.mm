#import "Sky.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

namespace {
constexpr int imageWidth = 640;
constexpr int imageHeight = 300;
constexpr double tau = 6.283185307179586;

struct RGB { float r, g, b; };
struct Point { double x, y; };
struct Rect { double x0, y0, x1, y1; };

float unit(double value) { return std::clamp(static_cast<float>(value), 0.f, 1.f); }
RGB blend(RGB a, RGB b, double amount) {
    const float t = unit(amount);
    return {a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t};
}
float luma(RGB c) { return 0.21f * c.r + 0.72f * c.g + 0.07f * c.b; }
uint8_t channel(float value) { return static_cast<uint8_t>(std::clamp(std::round(value), 0.f, 255.f)); }
float gain(float x, float lo, float hi) { return unit((x - lo) / (hi - lo)); }

template<size_t N>
bool inside(double x, double y, const std::array<Point, N>& shape) {
    bool hit = false;
    for (size_t i = 0, j = N - 1; i < N; j = i++) {
        const auto a = shape[i], b = shape[j];
        if ((a.y > y) != (b.y > y) && x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x) hit = !hit;
    }
    return hit;
}

bool inside(double x, double y, Rect box) {
    return x >= box.x0 && x <= box.x1 && y >= box.y0 && y <= box.y1;
}

bool skyAperture(int place, double x, double y) {
    switch (place) {
        case 0:
            return inside(x, y, std::array<Point, 7>{{{50,0},{175,0},{251,40},{250,144},
                                                    {214,201},{84,222},{79,123}}});
        case 1:
            return inside(x,y,std::array<Point, 4>{{{0,0},{215,120},{214,162},{0,118}}})
                || inside(x,y,std::array<Point, 4>{{{502,109},{627,34},{627,119},{502,151}}});
        case 2:
            return inside(x,y,std::array<Point, 4>{{{414,24},{507,17},{503,202},{408,212}}});
        case 3:
            return inside(x,y,std::array<Point, 4>{{{0,30},{324,82},{325,137},{0,142}}})
                || inside(x,y,std::array<Point, 4>{{{29,0},{314,0},{426,65},{159,39}}});
        case 4:
            return y < 146 && inside(x,y,std::array<Point, 11>{{{0,0},{627,0},{627,3},{602,16},
                {559,27},{517,37},{459,41},{395,79},{330,109},{231,140},{0,146}}});
        case 6:
            return inside(x,y,std::array<Point, 7>{{{0,0},{26,0},{144,46},{248,141},
                                                    {303,171},{304,195},{0,242}}})
                || inside(x,y,std::array<Point, 7>{{{627,0},{603,0},{490,44},{407,136},
                                                    {374,174},{374,192},{627,241}}})
                || inside(x,y,Rect{337,174,405,189});
        default: return false;
    }
}

// Color edges within the traced openings retain woodwork, vegetation and opaque trim.
float skyOpacity(RGB c, int place, double y) {
    const float blue = std::min(gain(c.b - c.r, 17, 51), gain(c.b - c.g, 5, 29))
                       * gain(c.b, 125, 189);
    const float cloud = gain(c.b, 184, 229) * gain(c.b - c.r, -9, 8)
                        * gain(37 - std::abs(c.g - c.r), 0, 22);
    const float amount = std::max(blue, cloud);
    return place == 4 && y < 145 ? amount : amount * gain(c.g, 78, 137);
}

struct HourLight {
    RGB skyTop, horizon, source;
    double daylight, twilight, direction, height;
    bool sun;
};

HourLight lightAt(int hour) {
    const double orbit = tau * (hour - 6) / 24;
    const double elevation = std::sin(orbit);
    // Five authored lighting palettes, interpolated around the 24-hour clock.
    struct Palette { int hour; RGB top, horizon, source; double daylight, twilight; };
    static constexpr std::array<Palette, 6> palettes{{
        {0, {17,24,60}, {53,61,111}, {158,191,255}, 0, 0},
        {5, {99,91,153}, {250,174,138}, {255,159,93}, .12, .85},
        {8, {65,135,203}, {183,224,244}, {255,224,177}, .72, .18},
        {12,{38,109,192}, {151,218,247}, {255,240,191}, 1, 0},
        {18,{109,68,132}, {255,132,95}, {255,159,93}, .12, .95},
        {24,{17,24,60}, {53,61,111}, {158,191,255}, 0, 0},
    }};
    size_t index = 0;
    while (index + 1 < palettes.size() - 1 && hour >= palettes[index + 1].hour) ++index;
    const auto& a = palettes[index];
    const auto& b = palettes[index + 1];
    const double t = static_cast<double>(hour - a.hour) / (b.hour - a.hour);
    const double daylight = a.daylight + (b.daylight - a.daylight) * t;
    const double twilight = a.twilight + (b.twilight - a.twilight) * t;
    const bool sun = hour >= 6 && hour <= 18;
    return {blend(a.top, b.top, t), blend(a.horizon, b.horizon, t),
            blend(a.source, b.source, t), daylight, twilight,
            (sun ? 1 : -1) * std::cos(orbit), std::abs(elevation), sun};
}

struct SkyWindow {
    double firstX, lastX, top, bottom, drift;
};
constexpr SkyWindow skyWindow[7] = {
    {81,237,13,119,0.12}, {40,577,34,136,0.21}, {423,496,37,115,-0.21},
    {21,302,14,113,0.19}, {22,369,23,141,0}, {0,0,0,0,0},
    {45,580,24,142,-0.16},
};

uint32_t noise(uint32_t seed) {
    seed ^= seed >> 16;
    seed *= 0x7feb352du;
    seed ^= seed >> 15;
    seed *= 0x846ca68bu;
    return seed ^ (seed >> 16);
}

constexpr std::array<std::array<int, 4>, 4> dither{{
    {{0,8,2,10}}, {{12,4,14,6}}, {{3,11,1,9}}, {{15,7,13,5}},
}};

constexpr int starWidth = 627;
constexpr int starHeight = 159;
using StarField = std::array<uint8_t, starWidth * starHeight>;

StarField starsFor(int place, int hour) {
    StarField stars{};
    for (int i = 0; i < 84; ++i) {
        const uint32_t key = noise(static_cast<uint32_t>(i + place * 187));
        // Keep the star field fixed so it does not jump at midnight.
        const int x = key % starWidth;
        const int y = static_cast<int>(key >> 16) % 157;
        const uint8_t glow = 114 + ((key >> 9) & 47u);
        stars[y * starWidth + x] = glow;
        if ((key & 7u) == 0u && x > 0 && x + 1 < starWidth && y > 0) {
            stars[y * starWidth + x - 1] = glow / 2;
            stars[y * starWidth + x + 1] = glow / 2;
            stars[(y - 1) * starWidth + x] = glow / 2;
            stars[(y + 1) * starWidth + x] = glow / 2;
        }
    }
    return stars;
}

RGB openSky(RGB original, RGB ambient, float mask, double x, double y, int ix, int iy,
            const HourLight& light, SkyWindow window, int hour,
            const StarField& stars) {
    const double spread = unit(y / (window.bottom + 26));
    const double band = std::floor(spread * 21 + dither[iy % 4][ix % 4] / 16.0) / 21;
    const double phase = unit(((hour + (light.sun ? -6 : (hour < 6 ? 6 : -18))) / 12.0));
    const double p = std::clamp(phase + window.drift * std::sin(phase * tau * .5), 0.0, 1.0);
    const double cx = window.firstX + (window.lastX - window.firstX) * p;
    const double cy = window.bottom + (window.top - window.bottom) * light.height;
    const double dx = x - cx, dy = y - cy;
    const double distance = dx * dx + dy * dy;
    RGB sky = blend(light.skyTop, light.horizon, band);
    sky = blend(sky, light.source, (light.sun ? 0.23 : 0.13) * std::exp(-distance / 7000));
    const double cloud = unit((luma(original) - 117) / 140.0);
    sky = blend(sky, blend({88,93,148}, {255,247,223}, light.daylight + 0.22 * light.twilight),
                cloud * (0.18 + light.daylight * 0.66 + light.twilight * 0.28));
    const int sx = static_cast<int>(x), sy = static_cast<int>(y);
    if (light.daylight < 0.29 && cloud < 0.48 && sx < starWidth && sy < starHeight) {
        const double star = stars[sy * starWidth + sx] / 180.0;
        sky = blend(sky, {217,231,252}, star * (1.0 - light.daylight * 2.85));
    }
    const double radius = light.sun ? 10 - 3 * light.height : 7;
    if (distance < radius * radius) {
        if (light.sun) {
            sky = dy < 3.5 ? RGB{255,244,181} : RGB{255,209,143};
        } else if ((dx - 3) * (dx - 3) + (dy + 3) * (dy + 3) > radius * radius * .82) {
            sky = ((ix + iy) % 6 == 0) ? RGB{191,207,244} : RGB{224,236,255};
        }
    }
    return blend(ambient, sky, mask);
}

struct Beam {
    // The top row is the aperture footprint; the lower row is projected across the floor.
    double left, right, top, bottom, center, spread, drift;
    int divisions;
};
constexpr Beam beams[7] = {
    {162,214,149,313,247,88,101,3}, {69,180,211,313,160,117,145,5},
    {415,497,222,313,445,105,88,3}, {25,281,148,307,245,142,86,6},
    {0,0,0,0,0,0,0,1}, {299,402,211,313,347,63,65,4},
    {341,400,218,313,351,96,76,6},
};

bool litSurface(int place, double x, double y, RGB c) {
    switch (place) {
        case 0: return inside(x,y,Rect{374,100,588,190}) || (y > 196 && c.r > c.b * 1.23f);
        case 1: return y > 214 && c.r > c.b * 1.12f;
        case 2: return y > 219 && x > 318;
        case 3: return y > 146 && (c.b > c.r * 1.18f || x > 445);
        case 5: return y > 211 && x > 235 && x < 485;
        case 6: return inside(x,y,std::array<Point, 4>{{{342,207},{397,207},{488,313},{247,313}}});
        default: return false;
    }
}

// Daylight is already painted in the base scene. Reduce its strongest fixed highlights,
// then draw separately positioned light and shadow panes.
float fixedGlare(RGB base, int place, double x, double y) {
    if (place == 4) return 0;
    const float warm = gain(base.r - base.b, 27, 76);
    const float bright = gain(luma(base), 143, 223);
    double strength = litSurface(place, x, y, base) ? 0.62 : 0.19;
    if (place == 0 && x > 373 && x < 590 && y > 96 && y < 190) {
        return gain(base.r - base.b, 8, 33) * gain(luma(base), 96, 155);
    }
    return warm * bright * strength;
}

RGB projection(RGB c, RGB original, int place, double x, double y, const HourLight& light) {
    const auto beam = beams[place];
    if (place == 0 && inside(x,y,Rect{375,101,589,188})) {
        const double left = 412 - light.direction * 37;
        const double rise = 104 + (1 - light.height) * 25;
        const double cut = y - (x - left) * (0.23 + 0.44 * light.height) - rise;
        const double pane = (x - left) / 27.0;
        if (pane > 0 && pane < 4 && cut >= 0 && cut < 27) {
            const double edge = pane - std::floor(pane);
            return edge < .11 ? blend(c, {28,38,53}, .25) :
                blend(c, light.source, 0.24 * (light.sun ? 1 : .42));
        }
        return c;
    }

    const double depth = (y - beam.top) / (beam.bottom - beam.top);
    if (depth < 0 || depth > 1 || !litSurface(place, x, y, original)) return c;
    const double center = (beam.left + beam.right) / 2 * (1 - depth)
        + (beam.center + beam.drift * light.direction) * depth;
    const double span = (beam.right - beam.left) / 2 * (1 - depth)
        + (beam.spread * (1.16 - light.height * .33)) * depth;
    const double pane = ((x - center) / span + 1) * 0.5 * beam.divisions;
    if (pane < 0 || pane >= beam.divisions) return c;
    const double cross = (y - beam.top) / (12 + 18 * depth + 9 * light.height);
    const bool frame = pane - std::floor(pane) < 0.12 || cross - std::floor(cross) < 0.15;
    if (frame) return blend(c, {27,25,50}, light.sun ? .27 : .20);
    RGB source = light.source;
    if (place == 3) source = blend(source, {126,243,230}, 0.43);
    if (place == 5) {
        static constexpr std::array<RGB,4> glass{{{227,119,178},{255,207,122},{140,161,236},{245,150,133}}};
        source = blend(source, glass[static_cast<int>(pane)], 0.57);
    }
    return blend(c, source, (light.sun ? 0.28 + light.twilight * 0.09 : 0.16)
                            * (1.0 - depth * 0.22));
}

struct Lamp { Point bulb; Point spill; double width, height; RGB light; };
constexpr RGB amber{242,170,102};
constexpr RGB blueLamp{102,217,239};
constexpr std::array<std::array<Lamp, 4>, 7> lamps{{
    {{{{447,25},{461,121},115,82,amber},{{0,0},{0,0},0,0,{}}}},
    {{{{267,26},{243,218},125,89,amber},{{449,22},{472,222},123,88,amber},
      {{295,80},{296,161},70,61,amber},{{422,80},{427,153},72,62,amber}}},
    {{{{307,111},{310,179},67,56,amber},{{0,0},{0,0},0,0,{}}}},
    {{{{421,186},{424,206},99,51,blueLamp},{{171,221},{174,227},93,45,blueLamp},
      {{338,15},{338,140},93,58,{190,225,245}},{{524,24},{520,140},91,58,{190,225,245}}}},
    {{{{0,0},{0,0},0,0,{}}}},
    {{{{326,174},{313,194},40,44,amber},{{383,175},{383,194},42,47,amber},
      {{123,21},{114,66},51,55,amber},{{346,182},{345,226},45,59,amber}}},
    {{{{342,41},{356,237},109,85,amber},{{359,94},{363,226},82,67,amber},
      {{370,126},{370,220},62,51,amber},{{375,145},{375,213},43,39,amber}}},
}};

RGB lamplight(RGB c, int place, double x, double y, const HourLight& light) {
    const double power = 1.0 - light.daylight;
    if (power < 0.24) return c;
    for (const Lamp& lamp : lamps[place]) {
        if (lamp.width == 0) continue;
        const double dx = (x - lamp.spill.x) / lamp.width;
        const double dy = (y - lamp.spill.y) / lamp.height;
        const double field = std::max(0., 1.0 - dx * dx - dy * dy);
        const double bx = x - lamp.bulb.x, by = y - lamp.bulb.y;
        const double core = bx * bx + by * by;
        const double highlight = gain(luma(c), 32, 170);
        c = blend(c, lamp.light, power * (0.30 * field * field * highlight +
                                          0.32 * std::exp(-core / 225.0)));
        if (core < 6) c = blend(c, blend(lamp.light, {255,250,219}, .75), power * 0.91);
    }
    return c;
}

struct WaterEdge { double x, first, last; };
constexpr std::array<WaterEdge, 8> coast{{
    {0,145,337},{98,145,331},{196,146,312},{287,150,289},
    {384,151,264},{464,159,244},{550,166,220},{627,190,197},
}};

WaterEdge coastline(double x) {
    for (size_t i = 1; i < coast.size(); ++i) {
        const auto left = coast[i - 1], right = coast[i];
        if (x <= right.x) {
            const double t = (x - left.x) / (right.x - left.x);
            return {x, left.first + (right.first - left.first) * t,
                       left.last + (right.last - left.last) * t};
        }
    }
    return coast.back();
}

RGB beachWater(RGB c, RGB original, double x, double y, const HourLight& light, int hour) {
    const auto edge = coastline(x);
    const double depth = y - edge.first;
    const double width = edge.last - edge.first;
    if (depth < 0 || depth > width ||
        (x > 365 && y < 194 && original.r > original.b * 0.93) ||
        (y > 246 && original.r > original.b * 1.08)) return c;
    const double t = unit(depth / std::max(width, 1.0));
    const double phase = hour * tau / 24;
    const double sea = std::sin(x * .029 + phase) * (1.1 + t * 3.7)
        + std::sin(x * .012 - phase * 2) * (1.3 + t * 3.5);
    const double period = 4.5 + 22.0 * std::pow(t, 1.42);
    const double contour = t * (12.4 - t * 5.7) + (sea + std::sin(phase)) / period;
    const double crest = contour - std::floor(contour);
    const uint32_t fleck = noise(static_cast<uint32_t>(static_cast<int>(x) / 2 + 251 * static_cast<int>(y)
                                     ));
    const RGB dark = blend({22,27,68}, {23,79,133}, light.daylight);
    const RGB aqua = blend({62,80,138}, {105,213,208}, light.daylight);
    const RGB tint = blend(dark, aqua, t * .57 + (fleck % 23u) * .009 + .17 * luma(original) / 255.0);
    c = blend(c, tint, 0.86 - 0.12 * t);
    if (crest < .16 && (fleck & 3u) != 0) {
        const RGB foam = blend({152,173,223}, {239,251,241}, light.daylight);
        c = blend(c, foam, (.35 + .26 * t) * (1.0 - crest));
    } else if (crest > .65 && crest < .85) {
        c = blend(c, dark, .28);
    }

    const double reflectionX = 192 - 170 * light.direction + std::sin(depth * .70 + phase) * (3.0 + 13.0 * t);
    const double reflectionWidth = 10 + t * (13 + (1 - light.height) * 24);
    if (std::abs(x - reflectionX) < reflectionWidth &&
        (fleck % 121u < 27u || crest < .11)) {
        const double reflection = 1 - std::abs(x - reflectionX) / reflectionWidth;
        c = blend(c, light.source, reflection * (0.48 + light.twilight * .22));
    }
    return c;
}

RGB exterior(RGB original, RGB changed, int place, double x, double y) {
    if (place == 5 && ((x > 257 && x < 446 && y < 131) ||
                      (x > 90 && x < 122 && y > 59 && y < 163))) {
        const bool jewel = (std::max({original.r, original.g, original.b}) -
                            std::min({original.r, original.g, original.b})) > 44 && luma(original) > 103;
        if (jewel) return blend(changed, original, .23);
    }
    return changed;
}

void paint(CGContextRef context, CGRect crop, CGRect cell, int place, int hour) {
    const auto light = lightAt(hour);
    const auto stars = starsFor(place, hour);
    auto* pixels = static_cast<uint8_t*>(CGBitmapContextGetData(context));
    for (int iy = 0; iy < imageHeight; ++iy) {
        const double y = (iy + 0.5) * crop.size.height / imageHeight + crop.origin.y - cell.origin.y;
        for (int ix = 0; ix < imageWidth; ++ix) {
            const double x = (ix + 0.5) * crop.size.width / imageWidth + crop.origin.x - cell.origin.x;
            auto* p = pixels + 4 * (iy * imageWidth + ix);
            const RGB original{static_cast<float>(p[0]), static_cast<float>(p[1]), static_cast<float>(p[2])};
            const float value = luma(original);
            const float diffuse = fixedGlare(original, place, x, y);
            const bool chalkboard = place == 0 && inside(x, y, Rect{374,96,590,190});
            const RGB baked = chalkboard ?
                RGB{24 + value * .11f, 46 + value * .17f, 49 + value * .11f} :
                RGB{value * .71f, value * .72f, value * .82f};
            const RGB base = blend(original, baked, diffuse);

            const double ambient = .36 + light.daylight * .58;
            const double rose = light.twilight * (.06 + .035 * (1 - light.direction));
            RGB reflected{static_cast<float>(base.r * (ambient + rose) + 8 - light.daylight * 7),
                          static_cast<float>(base.g * (ambient + .025) + 8 - light.daylight * 7),
                          static_cast<float>(base.b * (ambient + (1 - light.daylight) * .24) + 21 - light.daylight * 19)};
            reflected = exterior(original, reflected, place, x, y);

            float mask = 0;
            if (skyAperture(place, x, y)) mask = skyOpacity(original, place, y);
            if (mask > 0) {
                reflected = openSky(original, reflected, mask, x, y, ix, iy,
                                    light, skyWindow[place], hour, stars);
            }
            if (place == 4) {
                reflected = beachWater(reflected, original, x, y, light, hour);
            } else if (mask < .25) {
                reflected = projection(reflected, original, place, x, y, light);
                reflected = lamplight(reflected, place, x, y, light);
            }
            p[0] = channel(reflected.r);
            p[1] = channel(reflected.g);
            p[2] = channel(reflected.b);
        }
    }
}

void paintClock(CGContextRef context, CGRect crop, CGRect cell, int hour) {
    constexpr Point face{592.7,68.5};
    constexpr double rx = 15.5, ry = 15.7;
    const int left = static_cast<int>((face.x - rx - crop.origin.x + cell.origin.x) * imageWidth / crop.size.width);
    const int top = static_cast<int>((face.y - ry - crop.origin.y + cell.origin.y) * imageHeight / crop.size.height);
    const int right = static_cast<int>((face.x + rx - crop.origin.x + cell.origin.x) * imageWidth / crop.size.width);
    const int bottom = static_cast<int>((face.y + ry - crop.origin.y + cell.origin.y) * imageHeight / crop.size.height);
    const auto light = lightAt(hour);
    const RGB paper = blend({139,140,182}, {224,216,213}, light.daylight);
    const RGB ink = blend({44,46,76}, {54,46,67}, light.daylight);
    const double angle = (hour % 12) * tau / 12;
    const Point hand{7.2 * std::sin(angle), -7.2 * std::cos(angle)};
    auto* pixels = static_cast<uint8_t*>(CGBitmapContextGetData(context));
    for (int iy = std::max(0, top); iy <= std::min(imageHeight - 1, bottom); ++iy) {
        const double y = (iy + 0.5) * crop.size.height / imageHeight + crop.origin.y - cell.origin.y - face.y;
        for (int ix = std::max(0, left); ix <= std::min(imageWidth - 1, right); ++ix) {
            const double x = (ix + 0.5) * crop.size.width / imageWidth + crop.origin.x - cell.origin.x - face.x;
            const double radial = x * x / (rx * rx) + y * y / (ry * ry);
            if (radial > .96) continue;
            const double tickPosition = std::atan2(x, -y) * 12.0 / tau;
            const bool onTick = std::abs(tickPosition - std::round(tickPosition)) < .085 && radial > .56;
            const double length = (hand.x * x + hand.y * y) / (7.2 * 7.2);
            const bool hourHand = length >= 0 && length <= 1 &&
                                  std::abs(hand.x * y - hand.y * x) <= 5.95;
            const bool minuteHand = std::abs(x) <= 0.52 && y <= 0 && y >= -11.5;
            const bool pin = x * x + y * y < 1.7;
            RGB c = blend(paper, {172,165,182}, radial * .34 + (dither[iy % 4][ix % 4] < 6 ? .08 : 0));
            if (onTick || hourHand || minuteHand || pin || radial > .89) c = ink;
            auto* pixel = pixels + 4 * (iy * imageWidth + ix);
            pixel[0] = channel(c.r);
            pixel[1] = channel(c.g);
            pixel[2] = channel(c.b);
        }
    }
}

CGRect sourceCell(CGImageRef sheet, int place) {
    const size_t width = CGImageGetWidth(sheet), height = CGImageGetHeight(sheet);
    const size_t column = place % 2, row = place / 2;
    const size_t x = column * width / 2, y = row * height / 4;
    return CGRectMake(x, y, (column + 1) * width / 2 - x, (row + 1) * height / 4 - y);
}
} // namespace

CGImageRef WACreateSky(CGImageRef sheet, int place, int hour) {
    if (!sheet) return nullptr;
    place = std::clamp(place, 0, 6);
    hour = std::clamp(hour, 0, 23);
    const CGRect cell = sourceCell(sheet, place);
    CGRect crop = CGRectInset(cell, std::ceil(cell.size.width * .025), std::ceil(cell.size.height * .025));
    constexpr double ratio = static_cast<double>(imageWidth) / imageHeight;
    const double width = std::min(crop.size.width, crop.size.height * ratio), height = width / ratio;
    crop = CGRectIntegral(CGRectMake(CGRectGetMidX(crop) - width / 2,
                                    CGRectGetMidY(crop) - height / 2, width, height));
    if (CGRectIsEmpty(crop)) return nullptr;
    CGImageRef tile = CGImageCreateWithImageInRect(sheet, crop);
    if (!tile) return nullptr;

    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = srgb ? CGBitmapContextCreate(nullptr, imageWidth, imageHeight, 8,
        imageWidth * 4, srgb, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big) : nullptr;
    if (srgb) CGColorSpaceRelease(srgb);
    CGImageRef result = nullptr;
    if (context) {
        CGContextSetInterpolationQuality(context, kCGInterpolationNone);
        CGContextSetBlendMode(context, kCGBlendModeCopy);
        CGContextDrawImage(context, CGRectMake(0, 0, imageWidth, imageHeight), tile);
        paint(context, crop, cell, place, hour);
        if (place == 0) paintClock(context, crop, cell, hour);
        result = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
    }
    CGImageRelease(tile);
    return result;
}
