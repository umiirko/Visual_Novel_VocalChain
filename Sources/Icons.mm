#import "Icons.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdlib>
#include <initializer_list>

namespace {
constexpr int placeCount = 7;
constexpr int iconCount = 9;
using Color = uint32_t;

struct Point { int x; int y; };

// 모든 도형은 원본 픽셀 격자에 직접 칠한다.
struct Tile {
    int width;
    int height;
    std::array<UInt8, 64 * 32 * 4> rgba{};

    void dot(int x, int y, Color color) {
        if (x < 0 || y < 0 || x >= width || y >= height) return;
        auto* pixel = rgba.data() + (y * width + x) * 4;
        pixel[0] = static_cast<UInt8>(color >> 16);
        pixel[1] = static_cast<UInt8>(color >> 8);
        pixel[2] = static_cast<UInt8>(color);
        pixel[3] = 255;
    }

    void rect(int x, int y, int w, int h, Color color) {
        for (int row = y; row < y + h; ++row)
            for (int column = x; column < x + w; ++column)
                dot(column, row, color);
    }

    void line(Point a, Point b, Color color) {
        const int dx = std::abs(b.x - a.x);
        const int dy = -std::abs(b.y - a.y);
        const int sx = a.x < b.x ? 1 : -1;
        const int sy = a.y < b.y ? 1 : -1;
        int error = dx + dy;
        for (;;) {
            dot(a.x, a.y, color);
            if (a.x == b.x && a.y == b.y) return;
            const int twice = 2 * error;
            if (twice >= dy) { error += dy; a.x += sx; }
            if (twice <= dx) { error += dx; a.y += sy; }
        }
    }

    void poly(std::initializer_list<Point> points, Color color) {
        constexpr int unit = 256;
        for (int y = 0; y < height; ++y) {
            const int middle = 2 * y + 1;
            int crossings = 0;
            std::array<int, 64> edges{};
            Point last = points.end()[-1];
            for (Point next : points) {
                const int low = std::min(last.y, next.y) * 2;
                const int high = std::max(last.y, next.y) * 2;
                if (low <= middle && middle < high) {
                    edges[crossings++] = last.x * unit +
                        (next.x - last.x) * (middle - last.y * 2) * (unit / 2) / (next.y - last.y);
                }
                last = next;
            }
            std::sort(edges.begin(), edges.begin() + crossings);
            for (int i = 0; i + 1 < crossings; i += 2) {
                for (int x = 0; x < width; ++x) {
                    const int center = x * unit + unit / 2;
                    if (edges[i] <= center && center < edges[i + 1]) dot(x, y, color);
                }
            }
        }
    }

    NSImage* image() const {
        CFDataRef data = CFDataCreate(nullptr, rgba.data(), width * height * 4);
        if (!data) return nil;
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
        CFRelease(data);
        if (!provider) return nil;
        CGColorSpaceRef color = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGImageRef graphics = color ? CGImageCreate(width, height, 8, 32, width * 4, color,
            kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast, provider, nullptr, false,
            kCGRenderingIntentDefault) : nullptr;
        if (color) CGColorSpaceRelease(color);
        CGDataProviderRelease(provider);
        if (!graphics) return nil;
        NSBitmapImageRep* rep = [[NSBitmapImageRep alloc] initWithCGImage:graphics];
        CGImageRelease(graphics);
        if (!rep) return nil;
        NSImage* output = [[NSImage alloc] initWithSize:NSMakeSize(width, height)];
        output.cacheMode = NSImageCacheNever;
        [output addRepresentation:rep];
        return output;
    }
};

void classroom(Tile& t) {
    t.rect(0, 0, 64, 32, 0x827284);
    t.poly({{0, 0}, {31, 0}, {31, 5}, {18, 6}, {18, 23}, {0, 32}}, 0x67534e);
    t.poly({{1, 1}, {17, 6}, {17, 22}, {1, 27}}, 0x74a6e0);
    t.poly({{1, 17}, {5, 14}, {9, 16}, {13, 12}, {17, 15}, {17, 22}, {1, 27}}, 0x5c8152);
    t.line({1, 12}, {16, 14}, 0xdde6e1);
    t.line({7, 3}, {7, 24}, 0x3c3c50);
    t.line({12, 5}, {12, 23}, 0x3c3c50);
    t.poly({{0, 0}, {3, 0}, {4, 10}, {9, 21}, {5, 24}, {0, 25}}, 0xfbe2b0);
    t.line({2, 5}, {6, 20}, 0xe9b395);
    t.poly({{13, 3}, {17, 5}, {18, 14}, {22, 19}, {19, 21}, {16, 19}}, 0xf7d0a2);
    t.rect(21, 12, 7, 11, 0xa3724b);
    t.rect(22, 13, 5, 8, 0x564351);
    t.rect(22, 16, 5, 1, 0xcf9e6a);
    t.rect(23, 13, 1, 3, 0xc2b670);
    t.rect(25, 17, 1, 4, 0x90a6a1);
    t.rect(30, 9, 32, 12, 0x4c3b40);
    t.rect(31, 10, 30, 10, 0x305957);
    t.poly({{32, 11}, {47, 20}, {43, 20}, {32, 14}}, 0x819466);
    t.rect(30, 20, 33, 1, 0xbe9872);
    t.rect(48, 19, 2, 1, 0xe5c3a2);
    t.rect(34, 3, 14, 2, 0xb5a494);
    t.rect(35, 4, 12, 1, 0xffdfa9);
    t.poly({{18, 23}, {64, 21}, {64, 32}, {0, 32}}, 0xad784f);
    t.poly({{24, 24}, {43, 22}, {56, 32}, {34, 32}}, 0xd29c58);
    for (int row = 0; row < 3; ++row) {
        const int y = 23 + row * 3;
        const int w = 8 + row * 2;
        for (int x : {21 - row * 8, 37 - row * 4, 51 + row}) {
            t.rect(x + 1, y + 2, w - 2, 2, 0x5a4144);
            t.line({x + 2, y + 2}, {x + 2, y + 5}, 0x525368);
            t.line({x + w - 2, y + 2}, {x + w - 2, y + 5}, 0x343a46);
            t.rect(x, y, w, 2, 0xbe7b4b);
            t.rect(x + 1, y, w - 2, 1, 0xffce8a);
        }
    }
}

void gym(Tile& t) {
    t.rect(0, 0, 64, 32, 0x383844);
    t.poly({{0, 6}, {22, 14}, {44, 14}, {64, 6}, {64, 26}, {0, 26}}, 0x986245);
    t.poly({{15, 10}, {27, 6}, {42, 6}, {52, 10}, {52, 22}, {15, 22}}, 0xb38b72);
    t.rect(22, 12, 25, 11, 0x633341);
    t.rect(23, 13, 23, 1, 0xd09a54);
    t.rect(26, 14, 17, 7, 0x796977);
    for (int x = 27; x < 43; x += 3) t.rect(x, 14, 1, 7, 0x958190);
    t.poly({{0, 5}, {18, 12}, {18, 17}, {0, 12}}, 0x8ea8ba);
    t.poly({{64, 5}, {49, 11}, {49, 17}, {64, 11}}, 0xb3c8cf);
    for (int x = 3; x <= 17; x += 4) t.rect(x, 5 + x / 3, 1, 7, 0x453e43);
    for (int x = 50; x <= 62; x += 4) t.rect(x, 14 - (x - 48) / 2, 1, 7, 0x453e43);
    for (int y = 0; y <= 8; y += 4) {
        t.line({0, y}, {32, y / 2}, 0x9f816b);
        t.line({32, y / 2}, {63, y}, 0x9f816b);
        t.line({0, y + 2}, {32, y / 2}, 0x686375);
        t.line({32, y / 2}, {63, y + 2}, 0x686375);
    }
    t.rect(31, 0, 2, 13, 0x44475b);
    t.rect(30, 13, 5, 3, 0xffd9b3);
    t.rect(31, 15, 3, 1, 0xb5504d);
    t.dot(32, 16, 0xf0dcca);
    t.rect(0, 8, 7, 5, 0x573a43);
    t.rect(1, 9, 5, 3, 0xf3cebe);
    t.rect(3, 12, 4, 1, 0xd56d51);
    t.rect(4, 13, 2, 2, 0xe8dad1);
    t.rect(11, 3, 3, 1, 0xffe4ba);
    t.rect(49, 3, 3, 1, 0xffe4ba);
    t.poly({{0, 25}, {19, 21}, {46, 21}, {64, 25}, {64, 32}, {0, 32}}, 0xcc864e);
    t.poly({{5, 25}, {16, 22}, {26, 22}, {13, 32}, {0, 32}}, 0xeab471);
    t.poly({{45, 22}, {51, 23}, {64, 30}, {64, 32}, {50, 32}}, 0xf1b16b);
    for (int x = 2; x < 64; x += 6) t.line({24 + x / 4, 22}, {x, 31}, 0xa66747);
    t.line({0, 28}, {30, 22}, 0xf7d3a2);
    t.line({33, 22}, {63, 28}, 0xf7d3a2);
    t.line({21, 31}, {26, 27}, 0xffecd2);
    t.rect(26, 27, 12, 1, 0xffecd2);
    t.line({37, 27}, {43, 31}, 0xffecd2);
}

void bedroom(Tile& t) {
    t.rect(0, 0, 64, 32, 0xa47367);
    t.rect(0, 24, 64, 8, 0x6a4e52);
    t.rect(33, 3, 23, 21, 0x543e52);
    t.rect(34, 4, 21, 19, 0x77a8e3);
    t.poly({{34, 17}, {42, 13}, {47, 17}, {54, 16}, {55, 23}, {34, 23}}, 0x7c935e);
    t.rect(44, 4, 1, 20, 0x5a5368);
    t.rect(34, 15, 21, 1, 0xd8d9d9);
    t.rect(42, 7, 5, 2, 0xd8e7f1);
    t.rect(45, 6, 4, 2, 0xf7eee2);
    t.poly({{30, 3}, {38, 3}, {36, 14}, {34, 24}, {29, 24}, {31, 11}}, 0xfce0bd);
    t.poly({{51, 3}, {57, 3}, {56, 15}, {59, 23}, {54, 23}, {52, 17}}, 0xf3ceac);
    t.line({34, 5}, {32, 22}, 0xdda58e);
    t.line({54, 5}, {56, 21}, 0xd49b83);
    t.rect(2, 4, 17, 20, 0x67434b);
    t.rect(3, 5, 15, 18, 0x4b3c4e);
    constexpr Color spines[] = {0xbd806d, 0xc9b7a4, 0x667893, 0x96a87a, 0xe6ba7a};
    for (int y : {6, 12, 18}) {
        for (int x = 4; x < 18; ++x)
            t.rect(x, y + (x % 3 == 0), 1, 4 - (x % 3 == 0), spines[(x + y) % 5]);
        t.rect(2, y + 4, 17, 1, 0xca925e);
    }
    t.rect(0, 24, 17, 3, 0x64464c);
    t.rect(1, 21, 4, 5, 0x464254);
    t.dot(2, 23, 0xa399aa);
    t.rect(6, 23, 6, 3, 0xc3b1a5);
    t.rect(7, 24, 3, 1, 0x4b4e61);
    t.rect(17, 20, 14, 2, 0xc38b5d);
    t.rect(17, 20, 14, 1, 0xf1b77f);
    t.rect(19, 22, 2, 7, 0x62474b);
    t.rect(28, 22, 2, 7, 0x62474b);
    t.line({22, 19}, {24, 13}, 0x493e4c);
    t.poly({{24, 12}, {27, 13}, {28, 15}, {23, 15}}, 0xf7d6a8);
    t.poly({{41, 25}, {53, 21}, {63, 22}, {64, 32}, {32, 32}}, 0x9290b6);
    t.poly({{51, 23}, {56, 20}, {63, 20}, {64, 23}, {55, 24}}, 0xe5c8c3);
    t.line({42, 26}, {63, 25}, 0xbeb0c7);
    t.line({37, 29}, {63, 28}, 0xd3b2b8);
    t.line({35, 31}, {63, 30}, 0xba9eb9);
    t.rect(23, 28, 3, 2, 0x815a75);
    t.dot(23, 27, 0xd88aa1);
    t.dot(25, 26, 0xf4afba);
}

void pool(Tile& t) {
    t.rect(0, 0, 64, 32, 0x5b7588);
    t.poly({{0, 0}, {52, 0}, {46, 7}, {29, 11}, {0, 7}}, 0x52778e);
    for (int x = 1; x <= 51; x += 8) {
        t.line({x, 0}, {x * 3 / 5 + 3, 8}, 0xc8dbe0);
        t.line({x + 1, 0}, {x * 3 / 5 + 4, 8}, 0x344d68);
    }
    t.poly({{0, 6}, {32, 10}, {38, 16}, {0, 20}}, 0x8bb9dd);
    t.poly({{0, 14}, {8, 11}, {19, 13}, {29, 11}, {38, 16}, {0, 20}}, 0x649578);
    for (int x = 1; x < 37; x += 6) t.rect(x, 6 + x / 8, 1, 13 - x / 5, 0x435d75);
    t.line({0, 13}, {37, 13}, 0xdedcd2);
    t.poly({{0, 19}, {64, 15}, {56, 32}, {0, 32}}, 0x237a9e);
    t.poly({{0, 23}, {64, 17}, {53, 32}, {0, 32}}, 0x17a1b4);
    t.poly({{64, 18}, {64, 32}, {42, 32}}, 0xd9cbc3);
    for (int y = 26; y < 32; y += 3) t.line({53 - (y - 26), y}, {63, y - 1}, 0x9d8c90);
    for (int x = 1; x < 55; x += 4) {
        t.line({x, 21 - x / 9}, {x + 2, 21 - x / 9}, (x / 4) % 2 ? 0xffda75 : 0x264d91);
        t.line({x, 26 - x / 6}, {x + 2, 26 - x / 6}, (x / 4) % 2 ? 0x29588b : 0xe9c568);
        t.line({x, 30 - x / 7}, {x + 2, 29 - x / 7}, x % 3 ? 0x74c9cc : 0xbce4d6);
    }
    for (int x = 35; x < 64; x += 4)
        t.poly({{x, 9 - (x - 35) / 6}, {x + 4, 8 - (x - 35) / 6}, {x + 3, 12 - (x - 35) / 6}},
            (x / 4) % 2 ? 0xf5d166 : 0x33669d);
    t.rect(48, 27, 8, 2, 0xf1e6d6);
    t.rect(50, 29, 4, 3, 0xa29a9a);
    t.rect(56, 22, 6, 1, 0xe8dad1);
    t.rect(57, 23, 3, 2, 0x9a9297);
    for (int x : {5, 10}) {
        t.line({x, 31}, {x, 26}, 0xe3e7dc);
        t.line({x, 26}, {x + 2, 24}, 0xe3e7dc);
        t.line({x + 2, 24}, {x + 3, 26}, 0xe3e7dc);
        t.rect(x + 3, 26, 1, 5, 0x576d79);
    }
}

void beach(Tile& t) {
    t.rect(0, 0, 64, 32, 0x558ade);
    t.rect(0, 8, 64, 7, 0x749fe2);
    t.poly({{0, 12}, {3, 10}, {8, 10}, {9, 6}, {13, 5}, {14, 1}, {21, 1},
        {23, 4}, {22, 7}, {28, 8}, {30, 10}, {32, 10}, {33, 12}}, 0xa9c6ef);
    t.poly({{2, 11}, {9, 10}, {11, 7}, {14, 7}, {15, 3}, {19, 2}, {21, 4},
        {19, 6}, {24, 8}, {26, 10}, {18, 10}, {15, 11}}, 0xf7eee1);
    t.rect(0, 15, 64, 17, 0x1c6295);
    t.rect(0, 18, 64, 14, 0x348ea8);
    t.poly({{29, 16}, {35, 13}, {39, 12}, {43, 9}, {47, 9}, {49, 5}, {56, 7}, {59, 4}, {64, 3}, {64, 17}}, 0x425a53);
    t.poly({{36, 16}, {43, 12}, {47, 10}, {46, 14}, {51, 12}, {57, 8}, {59, 9}, {57, 13}, {64, 10}, {64, 17}}, 0x91877d);
    t.poly({{42, 15}, {47, 11}, {46, 15}, {54, 11}, {52, 15}, {61, 13}, {64, 14}, {64, 17}}, 0xd2ad91);
    t.line({34, 16}, {45, 16}, 0xe1c2a4);
    t.line({2, 17}, {24, 17}, 0x6db6cd);
    t.line({0, 21}, {23, 19}, 0x67b2c2);
    t.line({21, 21}, {46, 19}, 0x74b6c7);
    t.poly({{64, 19}, {58, 19}, {51, 21}, {45, 23}, {37, 25}, {24, 28}, {11, 30}, {7, 32}, {64, 32}}, 0x709eaf);
    t.poly({{64, 21}, {56, 22}, {49, 24}, {42, 27}, {28, 29}, {16, 32}, {64, 32}}, 0xc7a18f);
    t.poly({{64, 23}, {58, 24}, {53, 26}, {44, 28}, {32, 32}, {64, 32}}, 0xf2c798);
    t.line({7, 30}, {26, 27}, 0xffeee2);
    t.line({27, 27}, {47, 23}, 0xddf1e9);
    t.line({48, 23}, {63, 19}, 0xffeee2);
    t.line({0, 26}, {22, 23}, 0xa9dfd7);
    t.line({3, 26}, {10, 25}, 0xe4edde);
    for (Point grain : {Point{11, 28}, {18, 25}, {30, 24}, {34, 28}, {57, 27}, {48, 30}, {60, 29}})
        t.dot(grain.x, grain.y, 0xfbe1bb);
}

void glass(Tile& t, int x, int y, int w, int h) {
    constexpr Color panes[] = {0x5877b1, 0xb9768d, 0xddb465, 0x8d79b8, 0x6999bc};
    t.poly({{x, y + 3}, {x + w / 2, y}, {x + w, y + 3}, {x + w, y + h}, {x, y + h}}, 0x6c5063);
    for (int row = 2; row < h - 1; ++row) {
        const int edge = row < 3 ? 2 : 1;
        for (int column = edge; column < w - edge; ++column) {
            const Color color = row % 4 == 0 || column == w / 2 ? 0x574257 :
                panes[(row / 2 + column * 2 + x) % 5];
            t.dot(x + column, y + row, color);
        }
    }
}

void cathedral(Tile& t) {
    t.rect(0, 0, 64, 32, 0x483143);
    t.poly({{12, 0}, {48, 0}, {53, 23}, {9, 23}}, 0x685367);
    glass(t, 28, 1, 9, 13);
    glass(t, 20, 4, 7, 11);
    glass(t, 38, 4, 7, 11);
    glass(t, 8, 8, 6, 11);
    glass(t, 51, 8, 6, 11);
    for (int x : {2, 14, 46, 58}) {
        const int middle = x < 32 ? x + 5 : x - 5;
        t.line({x, 9}, {middle, 0}, 0xb99391);
        t.rect(x, 8, 3, 16, 0x927082);
        t.rect(x, 9, 1, 14, 0xbb9697);
        t.rect(x - 1, 13, 5, 1, 0x5d485e);
        t.rect(x - 1, 21, 5, 2, 0xac897d);
    }
    t.rect(32, 15, 1, 6, 0xffd28a);
    t.rect(30, 17, 5, 1, 0xffd28a);
    t.rect(27, 21, 11, 3, 0x9f6154);
    t.rect(27, 21, 11, 1, 0xead0bb);
    t.poly({{0, 23}, {64, 23}, {64, 32}, {0, 32}}, 0x7e667c);
    for (int x = 1; x < 63; x += 6) t.line({23 + x / 4, 23}, {x, 31}, 0xa58ba4);
    for (int y : {25, 28, 31}) t.rect(0, y, 64, 1, 0x9e8798);
    t.line({26, 30}, {31, 26}, 0xc9879a);
    t.line({28, 31}, {33, 27}, 0xf0ae8a);
    t.line({36, 25}, {41, 30}, 0xe2a083);
    for (int row = 0; row < 3; ++row) {
        const int y = 23 + 3 * row;
        const int w = 22 - 3 * row;
        t.rect(0, y, w, 3, 0x6a413c);
        t.rect(64 - w, y, w, 3, 0x6a413c);
        t.rect(0, y, w, 1, 0xc58961);
        t.rect(64 - w, y, w, 1, 0xc58961);
        t.rect(w - 2, y + 1, 2, 4, 0x985b47);
        t.rect(64 - w, y + 1, 2, 4, 0x985b47);
    }
}

void bridge(Tile& t) {
    t.rect(0, 0, 64, 32, 0x4e4d63);
    t.poly({{0, 3}, {31, 13}, {0, 29}}, 0x87abd3);
    t.poly({{64, 2}, {33, 13}, {64, 29}}, 0x8fa8cb);
    t.poly({{0, 17}, {31, 14}, {31, 21}, {0, 29}}, 0x8c966a);
    t.poly({{64, 16}, {33, 14}, {33, 21}, {64, 29}}, 0x8e9869);
    t.line({0, 9}, {31, 14}, 0xf1d1af);
    t.line({63, 10}, {33, 14}, 0xf3ddc0);
    t.rect(30, 13, 5, 6, 0x565166);
    t.rect(31, 14, 1, 2, 0xd3d0c8);
    t.rect(33, 14, 1, 2, 0xc1cdd5);
    t.poly({{27, 18}, {37, 18}, {57, 32}, {7, 32}}, 0x8c7a86);
    t.poly({{32, 19}, {36, 19}, {56, 32}, {25, 32}}, 0xe3ae82);
    for (int y : {20, 22, 25, 29}) t.line({30 - (y - 19) / 2, y}, {37 + (y - 19) * 3 / 2, y}, 0xb48677);
    t.line({32, 18}, {35, 31}, 0x977682);
    t.line({35, 18}, {51, 31}, 0x977682);
    for (int x : {23, 17, 9, 1}) {
        const int far = 31 - x;
        const int upperY = 12 - far * 2 / 5;
        const int lowerY = 19 + far * 2 / 5;
        t.line({x, upperY}, {x, lowerY}, 0x44465d);
        t.line({x + 1, upperY}, {x + 1, lowerY}, 0xc3ad9f);
        t.line({63 - x, upperY}, {63 - x, lowerY}, 0x44465d);
        t.line({62 - x, upperY}, {62 - x, lowerY}, 0xc3ad9f);
        t.line({x, upperY}, {x + far / 3, upperY - far / 5}, 0x97838a);
        t.line({63 - x, upperY}, {63 - x - far / 3, upperY - far / 5}, 0x97838a);
    }
    t.line({0, 20}, {30, 16}, 0x596276);
    t.line({0, 21}, {30, 17}, 0xc9b6a2);
    t.line({63, 20}, {34, 16}, 0x596276);
    t.line({63, 21}, {34, 17}, 0xc9b6a2);
    t.line({1, 13}, {8, 6}, 0xb5a096);
    t.line({61, 13}, {55, 6}, 0xb5a096);
    t.line({27, 0}, {31, 11}, 0x6a5765);
    t.line({31, 0}, {33, 7}, 0xf0c49b);
    t.line({33, 8}, {33, 10}, 0xf6d7a8);
    t.dot(33, 12, 0xe6b795);
}

void sun(Tile& t) {
    constexpr Color outline = 0xbc683d;
    constexpr Color light = 0xffd074;
    t.rect(7, 0, 2, 3, outline);
    t.rect(7, 13, 2, 3, outline);
    t.rect(0, 7, 3, 2, outline);
    t.rect(13, 7, 3, 2, outline);
    t.line({2, 2}, {3, 3}, light);
    t.line({12, 3}, {13, 2}, light);
    t.line({2, 13}, {3, 12}, light);
    t.line({12, 12}, {13, 13}, light);
    t.poly({{6, 3}, {10, 3}, {13, 6}, {13, 10}, {10, 13}, {6, 13}, {3, 10}, {3, 6}}, outline);
    t.poly({{6, 4}, {10, 4}, {12, 6}, {12, 10}, {10, 12}, {6, 12}, {4, 10}, {4, 6}}, light);
    t.rect(6, 5, 4, 2, 0xffecad);
    t.dot(5, 7, 0xffe29a);
    t.rect(7, 10, 4, 1, 0xeda559);
    for (Point ray : {Point{7, 1}, {1, 7}, {14, 7}, {7, 14}}) t.dot(ray.x, ray.y, light);
}

void moon(Tile& t) {
    t.poly({{7, 1}, {10, 1}, {8, 3}, {7, 5}, {7, 8}, {9, 10}, {12, 10}, {15, 8},
        {15, 11}, {12, 14}, {10, 15}, {6, 15}, {3, 13}, {1, 10}, {1, 7}, {3, 3}}, 0x837eaf);
    t.poly({{6, 2}, {8, 2}, {6, 5}, {6, 8}, {8, 11}, {12, 12}, {14, 10},
        {12, 13}, {10, 14}, {6, 14}, {3, 12}, {2, 10}, {2, 7}, {4, 4}}, 0xd9d9ed);
    t.line({5, 4}, {3, 7}, 0xf2ebde);
    t.line({3, 8}, {3, 10}, 0xf0e5dd);
    t.dot(5, 11, 0xb5b5d5);
    t.dot(12, 5, 0xd8caff);
    t.rect(12, 2, 1, 3, 0xe9d9c6);
    t.rect(11, 3, 3, 1, 0xf2e6d0);
}

struct Cache {
    NSImage* images[iconCount]{};

    Cache() {
        using Painter = void (*)(Tile&);
        constexpr Painter painters[] = {classroom, gym, bedroom, pool, beach, cathedral, bridge, sun, moon};
        for (int i = 0; i < iconCount; ++i) {
            const bool place = i < placeCount;
            Tile tile{place ? 64 : 16, place ? 32 : 16};
            painters[i](tile);
            images[i] = tile.image();
        }
    }
};
} // namespace

NSImage* WAIcon(int index) {
    if (index < 0 || index >= iconCount) return nil;
    static const Cache cache;
    return cache.images[index];
}
