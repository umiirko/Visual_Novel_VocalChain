#include "Game.hpp"
#include "Pitch.hpp"

#include <algorithm>
#include <array>
#include <cmath>

namespace waifu {
namespace {

using Localized = std::array<const char*, 3>;
constexpr Localized places[] = {
    {"교실", "教室", "Classroom"}, {"체육관", "体育館", "Gym"},
    {"방", "部屋", "Bedroom"}, {"수영장", "プール", "Pool"},
    {"해변", "海辺", "Beach"}, {"성당", "聖堂", "Cathedral"},
    {"육교", "歩道橋", "Footbridge"},
};
constexpr Localized characters[] = {
    {"츤데레", "ツンデレ", "Tsundere"}, {"쿨데레", "クーデレ", "Kuudere"},
    {"얀데레", "ヤンデレ", "Yandere"}, {"메가데레", "メガデレ", "Megadere"},
};
constexpr int lastPlace = std::size(places) - 1;
constexpr int lastCharacter = std::size(characters) - 1;
constexpr int lastLanguage = std::tuple_size_v<Localized> - 1;

constexpr Localized greetings[] = {
    {"뭐야, 내 소리가 신경 쓰여?", "なに、私の音が気になるの？", "What? You’re curious about my sound?"},
    {"들려? 그게 내 소리야.", "聞こえる？ それが私の音。", "Can you hear it? That’s my sound."},
    {"내 소리만 듣고 있었지?", "私の音だけ聞いてたよね？", "Mine is the only sound you hear, right?"},
    {"안녕! 네가 틀어 준 소리가 바로 나야!", "こんにちは！ 君が鳴らした音は私だよ！", "Hi! I’m the sound you just played!"},
};
constexpr Localized hugs[] = {
    {"뭐, 잠깐이라면 괜찮아.", "ま、少しだけならいいけど。", "Well, only for a moment."},
    {"응. 네 팔이 따뜻해.", "うん。腕、あったかいね。", "Mm. Your arms are warm."},
    {"조금만 더 꼭 안아 줘.", "もう少し強く抱きしめて。", "Hold me a little tighter."},
    {"좋아! 나도 꼭 안아 줄게!", "やった！ 私もぎゅってする！", "Yay! I’m hugging you back!"},
};
constexpr Localized releases[] = {
    {"자, 이제 숨 좀 쉬자.", "ほら、ちょっと息させて。", "Okay, let me breathe a little."},
    {"편해졌어. 고마워.", "楽になった。ありがとう。", "That’s more comfortable. Thanks."},
    {"한 번만 더 안아 줄래?", "もう一回だけ、抱きしめてくれる？", "Will you hold me one more time?"},
    {"응, 나중에 또 안아 줘!", "うん、あとでまた抱きしめてね！", "Okay! Hug me again later!"},
};
constexpr Localized praise[] = {
    {"그런 말, 갑자기 하지 마!", "そういうこと、急に言わないでよ！", "Don’t just spring that on me!"},
    {"…그 말은 기억해 둘게.", "……その言葉、覚えておく。", "…I’ll remember you said that."},
    {"한 번만 더, 나한테만 말해 줘.", "もう一回だけ、私だけに言って。", "Say it again. To me alone."},
    {"정말? 또 듣고 싶어!", "本当？ もう一回聞きたい！", "Really? I want to hear that again!"},
};
constexpr Localized soothing[] = {
    {"아, 알았어. 괜찮아.", "わ、わかった。もう平気。", "I-I got it. I’m fine now."},
    {"응. 조금 가라앉았어.", "うん。少し落ち着いた。", "Mm. I feel calmer now."},
    {"네가 옆에 있으면 괜찮아.", "そばにいてくれれば平気。", "I’m okay while you’re here."},
    {"좋아, 같이 숨을 고르자!", "うん、一緒に深呼吸しよ！", "Okay. Let’s take a breath together!"},
};
constexpr Localized strokes[] = {
    {"머리 흐트러지잖아… 한 번만 더.", "髪が乱れるじゃない……あと一回だけ。", "You’re messing up my hair… One more time."},
    {"그 손길, 편안해.", "その手、落ち着く。", "That feels soothing."},
    {"그 손, 조금만 더 여기 둬.", "その手、もう少しここに置いて。", "Keep your hand here a little longer."},
    {"헤헤, 손길이 부드러워!", "えへへ、手がやさしいね！", "Hehe, your touch is so gentle!"},
};
constexpr Localized withdrawals[] = {
    {"누가 계속해 달랬어?", "誰が続けてって言ったの？", "Who said you had to keep going?"},
    {"응, 이제 괜찮아.", "うん、もう大丈夫。", "Mm. I’m fine now."},
    {"손을 치워도 여기 있어 줄 거지?", "手を離しても、ここにいてくれるよね？", "You’ll stay even if you let go, right?"},
    {"고마워! 또 쓰다듬어 줘!", "ありがとう！ また撫でてね！", "Thanks! You can pet me again anytime!"},
};
constexpr Localized pins[] = {
    {"어울리는지… 한 번 봐 줘.", "似合うか……ちょっと見てよ。", "Just tell me… does it suit me?"},
    {"이 핀, 마음에 들어.", "このピン、気に入った。", "I like this hairpin."},
    {"네가 꽂아 준 거니까 간직할게.", "君がつけてくれたから、大事にするね。", "You put it on me. I’ll treasure it."},
    {"예쁘다! 네가 골랐어?", "かわいい！ 君が選んだの？", "It’s so cute! Did you pick it?"},
};
constexpr Localized unpins[] = {
    {"잘 챙겨 둬. 또 쓸 테니까.", "なくさないでよ。また使うから。", "Keep it safe. I’ll wear it again."},
    {"고마워. 머리가 편해졌어.", "ありがとう。髪が楽になった。", "Thanks. That’s more comfortable."},
    {"벗겨도 네가 준 건 내 거야.", "外しても、君がくれたものは私のだよ。", "Even off, it’s still the one you gave me."},
    {"다음에 또 꽂아 줄 거지?", "また今度つけてくれるよね？", "You’ll put it on me again, right?"},
};
constexpr Localized times[] = {
    {"창밖을 본 것뿐이야. 왜?", "窓の外を見ただけ。なに？", "I just looked out the window. What?"},
    {"빛이 바뀌었네. 소리도 달라졌어.", "光が変わったね。音も変わった。", "The light changed. So did the sound."},
    {"시간이 바뀌어도 계속 듣고 있어 줘.", "時間が変わっても、ずっと聞いててね。", "Keep listening, whatever time it is."},
    {"이 시간의 소리도 같이 들어 보자!", "この時間の音も一緒に聴こう！", "Let’s hear what this hour sounds like!"},
};
constexpr Localized visits[] = {
    {"여긴 어떤 소리가 나는지… 궁금하긴 해.", "ここでどんな音がするか……気にはなる。", "I am a little curious how I sound here."},
    {"여기선 울림이 달라. 들어 봐.", "ここは響きが違う。聞いてみて。", "It echoes differently here. Listen."},
    {"어디에 와도 내 소리는 알아듣겠지?", "どこに来ても、私の音ならわかるよね？", "You know my sound anywhere, right?"},
    {"여기서도 내 소리 한번 들어 봐!", "ここでも私の音、聴いてみて！", "Listen to how I sound here!"},
};

float boundedControl(float requested, float current) {
    return std::isfinite(requested) ? std::clamp(requested, 0.0f, 1.0f) : current;
}

int indexFor(float value, int last) {
    if (!std::isfinite(value)) return 0;
    return static_cast<int>(std::round(std::clamp(value, 0.0f, static_cast<float>(last))));
}

int languageOf(const State& state) { return indexFor(state.value[Language], lastLanguage); }
int characterOf(const State& state) { return indexFor(state.value[Character], lastCharacter); }
Space spaceOf(const State& state) { return spaceFor(indexFor(state.value[Place], lastPlace), characterOf(state)); }

const char* local(int lang, const Localized& text) { return text[lang]; }

std::string placeMessage(const State& before, const State& after, int lang) {
    const auto oldRoom = spaceOf(before);
    const auto newRoom = spaceOf(after);
    const bool longerReverb = newRoom.decay > oldRoom.decay;
    const bool longerDelay = newRoom.delayMs > oldRoom.delayMs;
    const char* reverb = longerReverb ? local(lang, {"장소를 옮겨 Reverb 잔향이 길어지고", "移動してReverbの残響が長くなり、", "Moving lengthened Reverb decay"})
                                      : local(lang, {"장소를 옮겨 Reverb 잔향이 짧아지고", "移動してReverbの残響が短くなり、", "Moving shortened Reverb decay"});
    const char* delay = longerDelay ? local(lang, {" Delay 간격이 늘었다.", "Delayの間隔が広がりました。", " and widened Delay spacing."})
                                    : local(lang, {" Delay 간격이 줄었다.", "Delayの間隔が狭まりました。", " and narrowed Delay spacing."});
    return std::string(reverb) + delay;
}

std::string eventMessage(const State& before, const State& after, Param param) {
    const int lang = languageOf(after);
    const bool increased = after.value[param] > before.value[param];
    switch (param) {
        case Hug:
            return increased ? local(lang, {"더 꼭 안아서 Compressor의 압축이 강해졌다.", "強く抱きしめてCompressorの圧縮が強まりました。", "Hugging tighter increased Compressor strength."})
                             : local(lang, {"포옹을 풀어서 Compressor의 압축이 약해졌다.", "腕を緩めてCompressorの圧縮が弱まりました。", "Loosening the hug reduced Compressor strength."});
        case Time: {
            const int hour = hourFor(after.value[Time]);
            const int period = hour >= 5 && hour < 10 ? 0 : hour >= 10 && hour < 17 ? 1 : hour >= 17 && hour < 21 ? 2 : 3;
            const Localized names[] = {{"아침", "朝", "morning"}, {"낮", "昼", "daytime"}, {"저녁", "夕方", "evening"}, {"밤", "夜", "night"}};
            const double change = toneFor(after).highShelfDb - toneFor(before).highShelfDb;
            const Localized up = {" 시간대로 바뀌어 EQ 고역이 증가하고 Low Cut이 조정됐다.", "になり、EQ高域が増加しLow Cutが変化しました。", ": EQ highs increased and Low Cut changed."};
            const Localized down = {" 시간대로 바뀌어 EQ 고역이 감소하고 Low Cut이 조정됐다.", "になり、EQ高域が減少しLow Cutが変化しました。", ": EQ highs decreased and Low Cut changed."};
            const Localized same = {" 시간대로 바뀌었지만 EQ와 Low Cut은 그대로다.", "になりましたが、EQとLow Cutは変わりません。", ": EQ and Low Cut stayed the same."};
            return std::string(names[period][lang]) + local(lang, std::abs(change)<1e-5 ? same : change>0 ? up : down);
        }
        case Warmth:
            return increased ? local(lang, {"칭찬으로 홍조가 짙어져 Saturation이 강해졌다.", "褒められて頬が赤くなり、Saturationが強まりました。", "Praise deepened her blush and increased Saturation."})
                             : local(lang, {"진정시켜 홍조가 옅어져 Saturation이 약해졌다.", "落ち着いて赤みが引き、Saturationが弱まりました。", "Soothing her softened the blush and reduced Saturation."});
        case Place: return placeMessage(before, after, lang);
        case Stroke:
            return increased ? local(lang, {"쓰다듬어서 De-esser의 치찰음 억제가 강해졌다.", "撫でてDe-esserの歯擦音抑制が強まりました。", "Stroking strengthened De-esser sibilance reduction."})
                             : local(lang, {"손을 거둬 De-esser의 치찰음 억제가 풀렸다.", "手を離してDe-esserの歯擦音抑制が解除されました。", "Withdrawing your hand released De-esser reduction."});
        case Pin:
            if(increased && after.value[PitchAmount]==0)
                return local(lang, {"머리핀을 꽂았지만 Pitch Correction 강도가 0%여서 음정은 그대로다.", "ヘアピンをつけましたが、Pitch Correctionの強さが0%なので音程は変わりません。", "Hairpin on. Pitch Correction is at 0%, so the pitch stays unchanged."});
            return increased ? local(lang, {"머리핀을 꽂아 음정이 고정되도록 Pitch Correction이 적용됐다.", "ヘアピンをつけ、音程を固定するPitch Correctionが効きました。", "Adding the hairpin applied Pitch Correction to lock the pitch."})
                             : local(lang, {"머리핀을 빼 Pitch Correction이 꺼지고 원래 음정으로 돌아왔다.", "ヘアピンを外し、Pitch Correctionが切れて元の音程に戻りました。", "Removing the hairpin disabled Pitch Correction and restored the original pitch."});
        case Character:
            return local(lang, {"캐릭터가 바뀌어 Reverb와 Delay의 울림이 달라졌다.", "キャラ変更でReverbとDelayの響きが変化しました。", "Changing character reshaped Reverb and Delay."});
        case Pan:
        case Seconds:
        case Language:
        default: return {};
    }
    return {};
}

Detail shelfRow(int lang, const Tone& before, const Tone& after) {
    return {local(lang, {"EQ 고역 이득", "EQ 高域ゲイン", "EQ high shelf gain"}), "dB", before.highShelfDb, after.highShelfDb};
}
Detail ratioRow(int lang, const Tone& before, const Tone& after) {
    return {local(lang, {"Compressor 압축비", "Compressor 圧縮比", "Compressor ratio"}), ":1", before.ratio, after.ratio};
}
Detail tapeRow(int lang, const Tone& before, const Tone& after) {
    return {local(lang, {"Saturation 테이프 혼합", "Saturation テープ量", "Saturation tape mix"}), "%", before.tape * 100, after.tape * 100};
}
Detail deessRow(int lang, const Tone& before, const Tone& after) {
    return {local(lang, {"De-esser 최대 감쇠", "De-esser 最大減衰", "De-esser max attenuation"}), "dB", before.deessDb, after.deessDb};
}
Detail pitchRow(int lang, const State& before, const State& after) {
    const auto correction = [](const State& state) {
        return state.value[Pin] >= 0.5f ? pitchAmount(characterOf(state)) * std::clamp(double(state.value[PitchAmount]), 0.0, 1.0) * 100 : 0;
    };
    return {local(lang, {"Pitch Correction 보정량", "Pitch Correction 補正量", "Pitch Correction amount"}), "%", correction(before), correction(after)};
}
Detail decayRow(int lang, const Space& before, const Space& after) {
    return {local(lang, {"Reverb 감쇠 시간", "Reverb 減衰時間", "Reverb decay time"}), local(lang, {"초", "秒", "s"}), before.decay, after.decay};
}
Detail delayRow(int lang, const Space& before, const Space& after) {
    return {local(lang, {"Delay 반복 간격", "Delay 反復間隔", "Delay repeat interval"}), "ms", before.delayMs, after.delayMs};
}

} // namespace

void Game::hug(float value) { state.value[Hug] = boundedControl(value, state.value[Hug]); }
void Game::time(float value) {
    if (std::isfinite(value)) state.value[Time] = hourFor(boundedControl(value, state.value[Time])) / 23.0f;
}
void Game::praise() { state.value[Warmth] = boundedControl(state.value[Warmth] + 0.25f, state.value[Warmth]); }
void Game::calm() { state.value[Warmth] = boundedControl(state.value[Warmth] - 0.25f, state.value[Warmth]); }
void Game::place(int room) { state.value[Place] = static_cast<float>(std::clamp(room, 0, lastPlace)); }
void Game::pan(float value) { state.value[Pan] = boundedControl(value, state.value[Pan]); }

const char* placeName(int room, int lang) {
    return places[std::clamp(room, 0, lastPlace)][std::clamp(lang, 0, lastLanguage)];
}

const char* characterName(int character, int lang) {
    return characters[std::clamp(character, 0, lastCharacter)][std::clamp(lang, 0, lastLanguage)];
}

std::string dialogue(const State& state, Action action) {
    const int character = characterOf(state);
    const int lang = languageOf(state);
    switch (action) {
        case Action::Hug: return (state.value[Hug] > 0 ? hugs : releases)[character][lang];
        case Action::Time: return times[character][lang];
        case Action::Praise: return praise[character][lang];
        case Action::Calm: return soothing[character][lang];
        case Action::Place: return visits[character][lang];
        case Action::Stroke: return strokes[character][lang];
        case Action::Withdraw: return withdrawals[character][lang];
        case Action::Pin: return (state.value[Pin] >= 0.5f ? pins : unpins)[character][lang];
        case Action::Character: return greetings[character][lang];
        case Action::Pan:
        case Action::Language: return {};
    }
    return {};
}

Event apply(Game& game, Action action, float value) {
    const State before = game.state;
    auto& controls = game.state.value;
    Param param = Count;
    switch (action) {
        case Action::Hug: param = Hug; game.hug(value); break;
        case Action::Time: param = Time; game.time(value); break;
        case Action::Praise: param = Warmth; game.praise(); break;
        case Action::Calm: param = Warmth; game.calm(); break;
        case Action::Place:
            param = Place;
            if (std::isfinite(value)) game.place(indexFor(value, lastPlace));
            break;
        case Action::Pan: param = Pan; game.pan(value); break;
        case Action::Stroke: param = Stroke; controls[Stroke] = boundedControl(controls[Stroke] + 0.25f, controls[Stroke]); break;
        case Action::Withdraw: param = Stroke; controls[Stroke] = 0; break;
        case Action::Pin: param = Pin; controls[Pin] = controls[Pin] < 0.5f ? 1 : 0; break;
        case Action::Character:
            param = Character;
            if (std::isfinite(value)) controls[Character] = indexFor(value, lastCharacter);
            break;
        case Action::Language:
            param = Language;
            if (std::isfinite(value)) controls[Language] = indexFor(value, lastLanguage);
            break;
    }
    const State after = game.state;
    if (param == Count || before.value[param] == after.value[param]) return {before, after, param, {}, false};
    return {before, after, param, eventMessage(before, after, param), true};
}

std::vector<Detail> detailRows(const Event& event) {
    if (!event.valid) return {};
    const int lang = languageOf(event.after);
    const auto before = toneFor(event.before);
    const auto after = toneFor(event.after);
    switch (event.param) {
        case Hug:
            return {{local(lang, {"Compressor 임계값", "Compressor しきい値", "Compressor threshold"}), "dBFS", before.threshold, after.threshold},
                    ratioRow(lang, before, after)};
        case Time: return {shelfRow(lang, before, after),
            {local(lang, {"EQ 250 Hz 이득", "EQ 250 Hz ゲイン", "EQ 250 Hz gain"}), "dB", before.lowBellDb, after.lowBellDb},
            {local(lang, {"EQ 2000 Hz 이득", "EQ 2000 Hz ゲイン", "EQ 2000 Hz gain"}), "dB", before.midBellDb, after.midBellDb},
            {local(lang, {"Low Cut 2차 목표", "Low Cut 2次 目標", "Low Cut 2-pole target"}), "%", 100*cutWeights(before.lowCutOrder)[0], 100*cutWeights(after.lowCutOrder)[0]},
            {local(lang, {"Low Cut 3차 목표", "Low Cut 3次 目標", "Low Cut 3-pole target"}), "%", 100*cutWeights(before.lowCutOrder)[1], 100*cutWeights(after.lowCutOrder)[1]},
            {local(lang, {"Low Cut 4차 목표", "Low Cut 4次 目標", "Low Cut 4-pole target"}), "%", 100*cutWeights(before.lowCutOrder)[2], 100*cutWeights(after.lowCutOrder)[2]},
            {local(lang, {"Low Cut 주파수", "Low Cut 周波数", "Low Cut frequency"}), "Hz", 80, 80}};
        case Warmth:
            return {tapeRow(lang, before, after),
                    {local(lang, {"Saturation 진공관 혼합", "Saturation 真空管量", "Saturation tube mix"}), "%", before.tube * 100, after.tube * 100}};
        case Place: {
            const auto oldRoom = spaceOf(event.before);
            const auto newRoom = spaceOf(event.after);
            return {decayRow(lang, oldRoom, newRoom),
                    {local(lang, {"Reverb 혼합", "Reverb ミックス", "Reverb mix"}), "%", oldRoom.mix * 100, newRoom.mix * 100},
                    delayRow(lang, oldRoom, newRoom),
                    {local(lang, {"Delay 피드백", "Delay フィードバック", "Delay feedback"}), "%", oldRoom.feedback * 100, newRoom.feedback * 100},
                    {local(lang, {"Delay 혼합", "Delay ミックス", "Delay mix"}), "%", oldRoom.wet * 100, newRoom.wet * 100}};
        }
        case Stroke:
            return {deessRow(lang, before, after),
                    {local(lang, {"De-esser 기준 주파수", "De-esser 基準周波数", "De-esser reference cutoff"}), "Hz", before.deessHz, after.deessHz}};
        case Pin: return {pitchRow(lang, event.before, event.after)};
        case Character: {
            const auto oldRoom = spaceOf(event.before);
            const auto newRoom = spaceOf(event.after);
            std::vector<Detail> rows;
            const auto addChange = [&rows](Detail row) {
                if (rows.size() < 5 && std::abs(row.before - row.after) > 1e-6) rows.push_back(row);
            };
            addChange(decayRow(lang, oldRoom, newRoom));
            addChange(delayRow(lang, oldRoom, newRoom));
            addChange(shelfRow(lang, before, after));
            addChange(pitchRow(lang, event.before, event.after));
            addChange(ratioRow(lang, before, after));
            addChange(tapeRow(lang, before, after));
            addChange(deessRow(lang, before, after));
            return rows;
        }
        case Pan:
        case Seconds:
        case Language:
        default: return {};
    }
    return {};
}

} // namespace waifu
