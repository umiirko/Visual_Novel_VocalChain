# Visual Novel VocalChain

**by umiirko**

**Source Preview · macOS · Logic Pro**

1990~2000년대 미연시 감성의 독립 오디오 플러그인입니다.
An independent audio plug-in inspired by 1990s–2000s visual novels.

[Visual Novel VocalChain](#visual-novel-vocalchain) &nbsp;·&nbsp; [작동 구조도 / How it works](#작동-구조도--how-it-works) &nbsp;·&nbsp; [설치 / Installation](#installation)

---

## Visual Novel VocalChain

**3.0.0 Source Preview · Audio Unit (AUv2) · Visual Novel VocalChain**

![네 캐릭터를 동시에 활성화한 3.0.0 편집기 / Four active characters](docs/images/waifu-audio.png)

입력 음성을 캐릭터로 표현하는 보컬 이펙터입니다. 같은 입력을 최대 네 명이 공유하며 인물마다 다른 음색과 효과를 적용할 수 있습니다.

A vocal effects plug-in that turns one input into up to four characters. Each character has an independent signal path and tone profile.

### 간단 사용법 / Quick guide

| 조작 / Interaction | Effect | 음향 변화 / Result |
| --- | --- | --- |
| 껴안기 / Hug | Compressor | 강도에 따라 다이내믹 압축 / Controls dynamic compression |
| 시간 / Time | EQ | 낮에는 250 Hz를 올리고 2·8 kHz를 줄이며 밤에는 반대로 조절 / Day boosts 250 Hz and cuts 2 and 8 kHz. Night reverses this. |
| 칭찬 · 진정 / Praise · Calm | Tape + Tube Saturation | 홍조와 함께 따뜻한 배음 변화 / Blush controls warm harmonic coloration |
| 장소 / Location | Reverb + Delay | 공간과 반향 변경 / Changes ambience and echoes |
| 좌우 화살표 / Left & right arrows | Pan · ADT | 한 명은 좌우 이동, 여러 명은 상대 지연 조절 / Pan in solo mode, relative timing with multiple voices |
| 쓰다듬기 · 손 거두기 / Pat · Withdraw | De-Esser | 치찰음 감소 또는 해제 / Reduces or releases sibilance |
| 머리핀 착용 · 해제 / Hairpin on · off | Pitch Correction | 단선율을 선택한 음계에 맞춰 보정 / Corrects a monophonic input to the selected scale |

- 캐릭터 4종과 장소 7곳, 24시간 조명. 시계 위에서 스크롤하거나 클릭한 채 위아래로 드래그하면 한 시간씩 이동합니다.
- Four character types, seven locations and 24-hour lighting. Scroll over the clock or drag it vertically to change the time by one hour.
- 설정에서 메시지 표시 시간과 언어(한국어·영어·일본어)를 변경할 수 있으며, **자세히 보기**로 음향 파라미터 수치를 확인할 수 있습니다.
- Settings let you change notification duration and language (Korean, English or Japanese). **Details** reveals the effect parameters.

**장소 / Locations:** 교실 Classroom · 체육관 Gym · 방 Room · 수영장 Pool · 해변 Beach · 성당 Church · 육교 Footbridge.


### 캐릭터와 세부 설정 / Characters and Manual

| 캐릭터 선택 / Characters | 세부 설정 / Manual |
| --- | --- |
| ![활성 및 비활성 초상화](docs/images/characters.png) | ![세부 조절 노브 다섯 개](docs/images/manual.png) |

1. 이름표를 눌러 초상화를 켜고 끕니다. 눈을 뜬 인물이 활성 상태입니다. 전부 끄면 지연을 맞춘 원음으로 돌아갑니다.
   Click the nameplate and toggle portraits. Open eyes indicate an active voice. Switching all voices off returns aligned dry audio.
2. 장면 속 인물을 클릭하면 노란 표시가 생깁니다. 포옹, 홍조, 쓰다듬기, 머리핀, 위치와 세부 설정은 인물별로 저장합니다. 시계와 장소는 공유합니다.
   Click a character in the scene to select it. The yellow marker identifies the target. Interaction settings, position and Manual controls are independent. Time and location are shared.
3. 여러 명일 때 왼쪽은 먼저, 오른쪽은 늦게 들립니다. 이웃에 다가가면 자리를 바꿉니다. 이때 좌우 밸런스는 중앙으로 유지합니다.
   With multiple voices, left is earlier and right is later. Neighbors swap order as they approach. Position does not pan the voices in this mode.
4. 설정 → 세부 설정에서 노브를 위아래로 끌거나 휠·방향키로 조절합니다. 더블클릭하면 기본값으로 돌아갑니다.
   Open Settings → Manual. Drag vertically, scroll or use the arrow keys. Double-click to reset.

| 조절 항목 / Control | 범위 / Range | 기본값 / Default |
| --- | --- | --- |
| De-esser | 3000–10000 Hz | 6500 Hz |
| Pitch Correction · Key | C–B | C |
| Scale | 반음계·장음계·자연단음계 / Chromatic, major, natural minor | Chromatic |
| Amount | 인물별 최대 보정량의 0–100% / Fraction of profile strength | 100% |
| Speed | 5–250 ms | 40 ms |

반음계에서는 키가 음 선택에 영향을 주지 않습니다. 짧은 응답 시간일수록 보정이 빠릅니다. 저샘플레이트에서 고역 셸프와 De-esser 기준 주파수는 각각 샘플레이트의 45%, 40% 이하로 제한합니다.

The key has no effect in chromatic mode. Shorter response times correct faster. The high shelf and De-esser cutoff are capped at 45% and 40% of the sample rate respectively.

### 작동 구조도 / How it works

실선은 오디오 경로, 점선은 화면과 호스트에서 전달하는 제어 신호입니다.
Solid arrows show audio flow. Dashed arrows show control signals.

```mermaid
flowchart TD
    UI["Character selection · Interaction · Manual · Time · Place"]
    AUTO["DAW automation / saved state"]
    STATE["AU parameters · active voices and individual settings"]
    UI -.-> STATE
    AUTO -.-> STATE
    IN["Mono or stereo input"]
    subgraph PATH["Independent path per character × 4"]
        PITCH["Pitch Correction · 32 ms nominal"]
        ADT["Tape ADT · 16 ms nominal"]
        TONE["80 Hz Low Cut → 250 Hz / 2 kHz bells → 8 kHz shelf<br/>De-esser → Compressor → Auto makeup → Tape + Tube"]
        SPACE["Solo pan or centered balance → dry + Reverb + Delay"]
        PITCH --> ADT --> TONE --> SPACE
    end
    IN --> PITCH
    IN --> DRY["Aligned dry · 48 ms nominal"]
    SPACE --> MIX["25 ms voice fades · normalized sum"]
    DRY --> MIX
    MIX --> FORMAT["Mono fold-down if needed"]
    FORMAT --> GUARD["Processed signal · −0.3 dBFS sample peak guard"]
    GUARD --> OUT["Output to DAW"]
    DRY -->|"Bypass / all voices off"| OUT
    STATE -.->|"Hairpin · Key · Scale · Amount · Speed"| PITCH
    STATE -.->|"Group position"| ADT
    STATE -.->|"Time · Pat · Hug · Blush · Profile"| TONE
    STATE -.->|"Place · Solo position"| SPACE
    STATE -.->|"Active voices"| MIX
```

80 Hz Low Cut은 자정에 2차, 오전·오후 6시에 3차, 정오에 4차입니다. 중간 시각에는 인접한 두 필터의 출력을 혼합합니다. 상세 창에는 전환이 끝났을 때의 목표 비율과 EQ 게인을 표시합니다.

The 80 Hz low cut uses 2 poles at midnight, 3 at 06:00 and 18:00, and 4 at noon. Intermediate hours blend adjacent filter outputs. Details show target weights and EQ gains.

[AU host](Sources/Unit.mm) · [Mixer](Sources/Mixer.hpp) · [PitchDSP](Sources/Pitch.cpp) · [Tape motion](Sources/ADT.hpp) · [ToneDSP](Sources/Tone.cpp) · [SpaceDSP](Sources/Space.cpp) · [Output guard](Sources/OutputGuard.hpp)

[소스 / Source](Sources/) · [상세 빌드 안내 / Build guide (KO)](BUILD-KO.txt)

---

## 프로젝트 안내 / Project notes

- 공간 효과는 실측 IR이 아닌 합성 모델입니다. / Spatial effects are synthesized, not measured IRs.

- 이미지는 3.0.0을 독립 AU 호스트에서 실행해 캡처했습니다. / Screenshots are from the 3.0.0 editor in an independent AU host.
- Apple Silicon, macOS 13 이상을 대상으로 빌드합니다. macOS 15.8.5에서 독립 AU 호스트로 검증했습니다. 3.0.0의 공식 auval, Logic Pro 세션 및 다른 기기에서의 동작은 미검증입니다. / Targets Apple Silicon on macOS 13+. Tested in an independent AU host on macOS 15.8.5. Official auval, Logic Pro sessions and other machines remain unverified for 3.0.0.
- 1·2세대 세션을 읽고 3세대 형식으로 저장합니다. 구버전에서 다시 열기 전에 원본 프로젝트를 보관하세요. / Reads state versions 1 and 2 and saves version 3. Keep a copy before migrating. The new filters change the sound of older settings.
- 현재 소스는 Preview이며 로컬 ad-hoc 서명 개발 빌드입니다. 공증된 설치 프로그램이나 배포 바이너리가 아닙니다. / This is a locally signed development build, not a notarized installer.
- Visual Novel VocalChain의 캐릭터·배경은 이 프로젝트용으로 생성한 이미지입니다. 도트 글꼴의 출처와 라이선스 고지는 [Assets/Fonts](Assets/Fonts/)를 참고하세요. 코드는 [GPLv3](LICENSE)로 제공되며 글꼴과 그림은 별도 조건을 따릅니다. / Visual Novel VocalChain's character and background artwork was generated for the project. The code is licensed under [GPLv3](LICENSE); fonts and artwork are subject to separate notices.

---

## 라이선스 / License

소프트웨어 코드, 빌드·테스트 스크립트 및 프로젝트 문서는 **GPL-3.0-only**입니다. 원화·배경·스크린샷과 글꼴에는 이 GPL 라이선스가 적용되지 않습니다. 별도 조건은 [ASSET-NOTICE.md](ASSET-NOTICE.md)를 참고하세요. / The original software code, build/test scripts and project documentation are licensed under GPL-3.0-only. Artwork, screenshots and fonts are excluded; see [ASSET-NOTICE.md](ASSET-NOTICE.md).

## 출력 안전성 / Output safety

처리 경로에 스테레오 연동 샘플 피크 보호를 적용합니다. −0.3 dBFS를 넘지 않도록 순간 게인을 줄이고 서서히 복원합니다. 바이패스는 고정 지연만 적용한 원본을 전달합니다. True-peak 리미터는 아니며 후단의 레벨은 별도로 관리해야 합니다. / A stereo-linked sample-peak guard reduces gain above −0.3 dBFS and releases gradually. Bypass passes through the original signal with the same fixed latency. This is not a true-peak limiter; downstream levels still need monitoring.

호스트에 보고하는 고정 지연은 약 48 ms입니다. 음정 처리 32 ms와 테이프 16 ms를 각각 샘플 단위로 반올림합니다. 여러 명일 때 기준점 양쪽 약 12 ms의 시간차와 작은 흔들림은 의도한 효과입니다. 모든 인물을 끄거나 내부 바이패스를 사용하면 같은 기준 지연의 원음을 전달합니다. 두 경우 모두 원음에 피크 제한을 적용하지 않습니다.

Reported latency is about 48 ms, with 32 ms and 16 ms rounded separately to samples. Group mode adds intentional offsets of approximately ±12 ms and subtle tape drift relative to that reference. Internal bypass and all-off pass aligned dry audio without peak limiting. Remove the plug-in from the live monitoring path when low latency is essential.

[변경 내역 / Change log](CHANGELOG.md)

<a id="installation"></a>

## 설치 / Installation

**준비 / Requirements:** Apple Silicon Mac · macOS 13+ · Logic Pro · Xcode Command Line Tools.

1. **Code → Download ZIP**을 선택한 뒤 압축을 풉니다. / Choose **Code → Download ZIP** and extract the archive.
2. Logic Pro의 작업을 저장하고 종료합니다. 터미널에서 개발 도구를 설치합니다 (이미 설치했으면 생략). / Save your work and quit Logic Pro. Install developer tools in Terminal if needed.

   ```sh
   xcode-select --install
   ```

3. 터미널에 `cd `를 입력하고 압축을 푼 저장소 폴더를 끌어다 놓은 다음 Return을 누릅니다. 아래 명령으로 Visual Novel VocalChain을 빌드하세요. / Type `cd `, drag the extracted repository folder into Terminal, press Return, and build Visual Novel VocalChain using the commands below.

```sh
bash build.sh
bash verify.sh --local
```

여기까지는 설치본을 변경하지 않습니다. 설치하려면 다음 단계를 진행하세요. / These checks leave your installation untouched. To install, continue below.

```sh
open build
mkdir -p "$HOME/Library/Audio/Plug-Ins/Components"
open "$HOME/Library/Audio/Plug-Ins/Components"
```

생성된 `WaifuAudio.component`를 열린 Components 폴더에 복사하세요. 기존 버전이 있으면 먼저 백업합니다. 내부 파일명과 AU 식별자는 기존 버전 호환을 위해 유지했습니다.
Copy the generated `WaifuAudio.component` into the open Components folder. Back up any existing version first.

```sh
auval -strict -v aufx WfA1 Wafu
```

Logic Pro → Audio FX → Audio Units → umiirko → Visual Novel VocalChain.


**문제가 생기면 / Troubleshooting:** Logic의 Plug-in Manager에서 해당 플러그인을 재검사하세요. 로컬 개발 빌드이므로 macOS 보안 설정을 끄지 마세요. 제거하거나 이전 버전으로 되돌릴 때는 Logic을 종료한 후 해당 앱 또는 컴포넌트만 옮기세요.
Rescan the relevant plug-in in Logic's Plug-in Manager. Do not disable macOS security for a development build. Quit Logic before removing the specific app or component, or restoring a backup.

