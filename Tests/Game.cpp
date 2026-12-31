#include "Game.hpp"
#include "Check.hpp"
#include "Pitch.hpp"
#include <cmath>
#include <limits>
#include <string>
using namespace waifu;

int main() {
    for(int lang=0;lang<3;++lang) {
        Game test;
        test.state.value[Language]=lang;
        test.state.value[PitchAmount]=0;
        CHECK(apply(test,Action::Pin).message.find("0%")!=std::string::npos);
        for(int hour=0;hour<24;++hour) {
            auto e=apply(test,Action::Time,hour/23.f);
            auto rows=detailRows(e);
            CHECK(rows.size()==7 && rows[6].after==80);
            CHECK(std::abs(rows[3].after+rows[4].after+rows[5].after-100)<1e-6);
            if(hour%6==0) CHECK(rows[3+(hour<=12?hour/6:1)].after>99.99);
        }
    }
    Game g;
    auto hug = apply(g, Action::Hug, 2.0f);
    CHECK(hug.valid && hug.param == Hug && hug.after.value[Hug] == 1.0f);
    const auto hugDetail = detailRows(hug);
    CHECK(hugDetail.size() == 2 && hugDetail[0].before == toneFor(hug.before).threshold);
    CHECK(hugDetail[1].after == toneFor(hug.after).ratio);
    CHECK(!apply(g, Action::Hug, 1.0f).valid);
    CHECK(!apply(g, Action::Hug, std::numeric_limits<float>::quiet_NaN()).valid);
    auto time = apply(g, Action::Time, 0.0f);
    CHECK(time.valid && detailRows(time).front().after == toneFor(time.after).highShelfDb);
    for (int i = 1; i <= 4; ++i) {
        auto praise = apply(g, Action::Praise);
        CHECK(praise.valid && praise.after.value[Warmth] == i * 0.25f);
        CHECK(std::abs(detailRows(praise)[0].after - toneFor(praise.after).tape * 100.0) < 1e-10);
    }
    CHECK(!apply(g, Action::Praise).valid);
    for (int i = 3; i >= 0; --i) {
        auto calm = apply(g, Action::Calm);
        CHECK(calm.valid && calm.after.value[Warmth] == i * 0.25f);
    }
    CHECK(!apply(g, Action::Calm).valid);
    for (int oldRoom = 0; oldRoom < 7; ++oldRoom) {
        for (int newRoom = 0; newRoom < 7; ++newRoom) {
            g.place(oldRoom);
            auto place = apply(g, Action::Place, static_cast<float>(newRoom));
            CHECK(place.valid == (oldRoom != newRoom));
            if (!place.valid) continue;
            const auto rows = detailRows(place);
            CHECK(rows.size() == 5 && rows[0].after == spaceFor(newRoom).decay);
            CHECK(rows[2].after == spaceFor(newRoom).delayMs);
            CHECK(rows[1].after == spaceFor(newRoom).mix * 100.0);
            CHECK(place.message.find("Reverb") != std::string::npos);
            CHECK(place.message.find("Delay") != std::string::npos);
        }
    }
    auto pan = apply(g, Action::Pan, 0.1f);
    CHECK(pan.valid && pan.message.empty() && detailRows(pan).empty());

    Game scene;
    constexpr float noon = 12.f / 23;
    auto afternoon = apply(scene, Action::Time, 17.f / 23);
    CHECK(afternoon.message.find("저녁") != std::string::npos);
    auto morning = apply(scene, Action::Time, 7.f / 23);
    CHECK(morning.message.find("아침") != std::string::npos);
    auto midday = apply(scene, Action::Time, 0.52f);
    CHECK(midday.after.value[Time] == noon && midday.message.find("낮") != std::string::npos);

    for (int language = 0; language < 3; ++language) {
        Game localized;
        CHECK(apply(localized, Action::Language, float(language)).message.empty());
        std::string precedingGreeting;
        for (int character = 0; character < 4; ++character) {
            auto role = apply(localized, Action::Character, float(character));
            CHECK(role.valid == (character != 0));
            CHECK(localized.state.value[Character] == character);
            const auto greeting = dialogue(localized.state, Action::Character);
            CHECK(!greeting.empty() && greeting != precedingGreeting);
            precedingGreeting = greeting;
            if (role.valid) {
                const auto rows = detailRows(role);
                CHECK(rows.size() >= 2 && rows.size() <= 5);
                CHECK(rows[0].after == spaceFor(0, character).decay);
                CHECK(rows[1].after == spaceFor(0, character).delayMs);
            }
            auto move = apply(localized, Action::Place, 2);
            CHECK(detailRows(move)[0].after == spaceFor(2, character).decay);
            CHECK(detailRows(move)[0].unit == std::string(language == 0 ? "초" : language == 1 ? "秒" : "s"));
            localized.place(0);

            for (int step = 1; step <= 4; ++step) {
                const auto stroke = apply(localized, Action::Stroke);
                const auto tone = toneFor(stroke.after);
                CHECK(stroke.valid && stroke.after.value[Stroke] == step * 0.25f);
                CHECK(stroke.message.find("De-esser") != std::string::npos);
                CHECK(detailRows(stroke)[0].after == tone.deessDb);
                CHECK(detailRows(stroke)[1].after == tone.deessHz);
            }
            CHECK(!apply(localized, Action::Stroke).valid);
            const auto withdraw = apply(localized, Action::Withdraw);
            CHECK(withdraw.valid && withdraw.param == Stroke && detailRows(withdraw)[0].after == 0);
            CHECK(!apply(localized, Action::Withdraw).valid);

            const auto pin = apply(localized, Action::Pin);
            CHECK(pin.valid && pin.param == Pin && pin.after.value[Pin] == 1);
            CHECK(pin.message.find("Pitch Correction") != std::string::npos);
            CHECK(detailRows(pin)[0].after == pitchAmount(character) * pin.after.value[PitchAmount] * 100);
            const auto unpin = apply(localized, Action::Pin);
            CHECK(unpin.valid && unpin.after.value[Pin] == 0 && detailRows(unpin)[0].after == 0);
            CHECK(unpin.message != pin.message);
        }
    }
    CHECK(std::string(characterName(1, 1)) == "クーデレ");
    CHECK(std::string(placeName(6, 2)) == "Footbridge");
}
