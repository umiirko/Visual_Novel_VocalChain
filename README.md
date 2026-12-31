# Visual Novel VocalChain

**by umiirko**

**Source Preview · macOS · Logic Pro**

1990~2000년대 미연시 감성의 독립 오디오 플러그인입니다.  
An independent audio plug-in inspired by 1990s–2000s visual novels.

[Visual Novel VocalChain](#visual-novel-vocalchain) &nbsp;·&nbsp; [작동 구조도 / How it works](#작동-구조도--how-it-works) &nbsp;·&nbsp; [설치 / Installation](#installation)

---

## Visual Novel VocalChain

**2.1.4 Preview · Audio Unit (AUv2) · Visual Novel Vocal Chain**

<p align="center">
  <img src="docs/images/waifu-audio.png" alt="Original editor (2.1.1, before the product rename), church scene and character interaction menu" width="640">
</p>

음원 자체를 캐릭터로 표현한 1990~2000년대 일본 미연시풍 보컬 체인입니다. 노브 대신 캐릭터와의 상호작용, 장소, 시간대를 선택해 소리를 바꿉니다.

A visual-novel-inspired Vocal Chain that personifies your audio as a character. Shape the sound through interactions, locations and time of day rather than conventional knobs.

### 간단 사용법 / Quick guide

| 조작 / Interaction | Effect | 음향 변화 / Result |
| --- | --- | --- |
| 껴안기 / Hug | Compressor | 강도에 따라 다이내믹 압축 / Controls dynamic compression |
| 시간 / Time | EQ | 낮에는 밝게, 밤에는 부드럽고 어둡게 / Brighter by day, darker at night |
| 칭찬 · 진정 / Praise · Calm | Tape + Tube Saturation | 홍조와 함께 따뜻한 배음 변화 / Blush controls warm harmonic coloration |
| 장소 / Location | Reverb + Delay | 공간과 반향 변경 / Changes ambience and echoes |
| 좌우 화살표 / Left & right arrows | Pan | 캐릭터 위치에 따라 좌우 이동 / Pans with character position |
| 쓰다듬기 · 손 거두기 / Pat · Withdraw | De-Esser | 치찰음 감소 또는 해제 / Reduces or releases sibilance |
| 머리핀 착용 · 해제 / Hairpin on · off | Pitch Correction | 단선율 음정을 가까운 반음으로 보정 / Corrects monophonic pitch to the nearest semitone |

- 캐릭터 4종과 장소 7곳, 24시간 조명. 시계 위에서 스크롤하거나 클릭한 채 위아래로 드래그하면 한 시간씩 이동합니다.
- Four character types, seven locations and 24-hour lighting. Scroll over the clock or drag it vertically to change the time by one hour.
- 설정에서 메시지 표시 시간과 언어(한국어·영어·일본어)를 변경할 수 있으며, **자세히 보기**로 음향 파라미터 수치를 확인할 수 있습니다.
- Settings let you change notification duration and language (Korean, English or Japanese). **Details** reveals the effect parameters.

**장소 / Locations:** 교실 Classroom · 체육관 Gym · 방 Room · 수영장 Pool · 해변 Beach · 성당 Church · 육교 Footbridge.


### 작동 구조도 / How it works

실선은 오디오 신호 경로, 점선은 캐릭터 조작과 DAW 자동화에 따른 제어 신호입니다.  
Solid arrows show audio flow; dashed arrows show parameter control from interactions and DAW automation.

```mermaid
flowchart TD
    UI["Visual novel interface<br/>Hug · Pat · Praise · Hairpin · Time · Place · Position · Character"]
    AUTO["DAW automation / saved state"]
    STATE["AU parameter state<br/>Character profiles · smoothed control values"]
    UI --> STATE
    AUTO --> STATE

    IN["Audio input<br/>Mono or stereo"]
    PITCH["PitchDSP<br/>Fixed 32 ms delay + optional pitch correction"]
    TONE["ToneDSP<br/>High-shelf EQ → De-Esser → Compressor<br/>→ Auto makeup → Tape + Tube Saturation"]
    SPACE["SpaceDSP<br/>Pan → Parallel dry / Reverb / Feedback Delay<br/>→ Wet-dry sum"]
    SELECT{"Internal bypass"}
    FORMAT["Output channel formatting<br/>Mono fold-down if required"]
    GUARD["Output guard<br/>−0.3 dBFS sample peak ceiling<br/>Processed path only"]
    OUT["Audio output to DAW"]

    IN --> PITCH
    PITCH -->|"Processed signal"| TONE
    TONE --> SPACE
    SPACE -->|"Effects path"| SELECT
    PITCH -->|"32 ms aligned dry"| SELECT
    SELECT --> FORMAT
    FORMAT --> GUARD
    GUARD --> OUT

    STATE -.->|"Hairpin · Character"| PITCH
    STATE -.->|"Time · Pat · Hug · Blush · Character"| TONE
    STATE -.->|"Place · Position · Character"| SPACE
```

*Bypass 선택 시 효과 경로 대신 동일 지연의 원신호를 전달하며, 출력 피크 보호도 건너뜁니다.*  
*Internal bypass selects the time-aligned dry signal and skips the peak guard.*

[AU host](Sources/Unit.mm) · [PitchDSP](Sources/Pitch.cpp) · [ToneDSP](Sources/Tone.cpp) · [SpaceDSP](Sources/Space.cpp) · [Output guard](Sources/OutputGuard.hpp)

[소스 / Source](Sources/) · [상세 빌드 안내 / Build guide (KO)](BUILD-KO.txt)

---

## 프로젝트 안내 / Project notes

- 공간 효과는 실측 IR이 아닌 합성 모델입니다. / Spatial effects are synthesized, not measured IRs.

- 위 이미지는 2.1.1의 실제 편집기 캡처이며, 2.1.4에서 편집기 외형은 변경되지 않았습니다. / Actual 2.1.1 editor capture; the editor is unchanged in 2.1.4.
- Apple Silicon 전용 AUv2로 macOS 13 이상을 대상으로 빌드하며 macOS 15.8.5에서 소스 빌드·독립 AU 호스트 검증을 완료했습니다. 다른 Mac·macOS·DAW의 설치 및 실제 세션 호환성은 별도 검증이 필요합니다. / Apple Silicon-only AUv2, targeting macOS 13+, built and tested on macOS 15.8.5 with an independent AU host. Other Macs, OS versions and DAW workflows are not verified.
- 현재 소스는 Preview이며 로컬 ad-hoc 서명 개발 빌드입니다. 공증된 설치 프로그램이나 배포 바이너리가 아닙니다. / This is a locally signed development build, not a notarized installer.
- Visual Novel VocalChain의 캐릭터·배경은 이 프로젝트용으로 생성한 이미지입니다. 도트 글꼴의 출처와 라이선스 고지는 [Assets/Fonts](Assets/Fonts/)를 참고하세요. 코드는 [GPLv3](LICENSE)로 제공되며 글꼴과 그림은 별도 조건을 따릅니다. / Visual Novel VocalChain's character and background artwork was generated for the project. The code is licensed under [GPLv3](LICENSE); fonts and artwork are subject to separate notices.

---

## 라이선스 / License

소프트웨어 코드, 빌드·테스트 스크립트 및 프로젝트 문서는 **GPL-3.0-only**입니다. 원화·배경·스크린샷과 글꼴에는 이 GPL 라이선스가 적용되지 않습니다. 별도 조건은 [ASSET-NOTICE.md](ASSET-NOTICE.md)를 참고하세요. / The original software code, build/test scripts and project documentation are licensed under GPL-3.0-only. Artwork, screenshots and fonts are excluded; see [ASSET-NOTICE.md](ASSET-NOTICE.md).

## 출력 안전성 / Output safety

2.1.2는 처리 경로에 스테레오 연동 샘플 피크 보호를 적용합니다. −0.3 dBFS를 넘지 않도록 순간 게인을 줄이고 서서히 복원합니다. 바이패스는 고정 지연만 적용한 원본을 전달합니다. True-peak 리미터는 아니며 후단의 레벨은 별도로 관리해야 합니다. / A stereo-linked sample-peak guard reduces gain above −0.3 dBFS and releases gradually. Bypass passes through the original signal with the same fixed latency. This is not a true-peak limiter; downstream levels still need monitoring.

2.1.4는 머리핀 및 내부 바이패스 상태와 관계없이 약 32 ms의 고정 지연을 보고합니다. 44.1·48·96 kHz 독립 AU 호스트에서 실제 첫 임펄스와 보고 지연의 일치 및 자동화 전환을 검증했습니다. DAW의 실시간 저지연 모니터링에는 플러그인을 제거하는 편이 좋습니다. / 2.1.4 reports a fixed ~32 ms latency regardless of Pitch Correction or internal bypass. Impulse alignment and automated toggles passed independent AU-host tests at 44.1, 48 and 96 kHz. Remove the plug-in from a live-monitoring path if low latency is needed.

[변경 내역 / Change log](CHANGELOG.md)

<a id="installation"></a>

## 설치 / Installation

**준비 / Requirements:** Apple Silicon Mac · macOS 13+ · Logic Pro · Xcode Command Line Tools.

1. 비공개 저장소인 경우 접근 권한이 있는 계정으로 로그인하고 **Code → Download ZIP**을 선택한 뒤 압축을 풉니다. / If the repository is private, sign in with repository access; choose **Code → Download ZIP**, then unzip.
2. Logic Pro의 작업을 저장하고 종료합니다. 터미널에서 개발 도구를 설치합니다 (이미 설치했으면 생략). / Save your work and quit Logic Pro. Install developer tools in Terminal if needed.

   ```sh
   xcode-select --install
   ```

3. 터미널에 `cd `를 입력하고 압축을 푼 저장소 폴더를 끌어다 놓은 다음 Return을 누릅니다. 아래 명령으로 Visual Novel VocalChain를 빌드하세요. / Type `cd `, drag the extracted repository folder into Terminal, press Return, and build Visual Novel VocalChain using the commands below.

```sh
bash build.sh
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

