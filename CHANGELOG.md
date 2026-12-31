# Changelog

## 3.0.0 — Source preview

- 시간대별 80 Hz Low Cut과 세 대역 EQ를 적용했습니다.
- 0~4명 토글과 인물별 상태, 테이프 시간차 및 지연 보상을 추가했습니다.
- 팝업을 내용에 맞춰 줄이고 세부 설정에 도트 노브 다섯 개를 넣었습니다.

- AU 지연은 약 48 ms입니다. 기존 상태 형식 1·2를 읽으며 새 상태 형식은 3입니다.
- 여러 버퍼에 걸친 자동화와 인물별 세부 설정을 수정했습니다. Low Cut 상세값은 각 필터의 목표 혼합 비율을 표시합니다.
- Four independent paths, tape timing, time-based filters, compact dialogs and per-character Manual controls. The latency reference is approximately 48 ms. State version 3 reads versions 1 and 2.

## 2.1.4 — Visual Novel VocalChain by umiirko
- Renamed product and manufacturer display names and documentation.
- Audio Unit manufacturer/subtype (Wafu/WfA1), bundle identifier, component filename, DSP and saved state format are unchanged for compatibility.

## 2.1.3 — Source preview
- Fixed AU host latency reporting at approximately 32 ms for active, bypass, and both Pitch Correction states. Delayed dry audio and the corrected path share a nominal timeline.
- Removed latency change notifications from parameter toggles and the audio render path. Sample-rate changes still report latency changes when necessary.
- Verified 24 impulse cases and 36 automated pitch toggles at 44.1, 48, and 96 kHz; repeated the 336-case output-guard regression with no sample-peak overloads.
- This intentionally adds about 32 ms latency even with Pitch Correction off. Low-latency monitoring requires bypassing/removing the plug-in at the DAW level; internal bypass remains time-aligned.

## 2.1.2 — Source preview
- Added a stereo-linked, zero-lookahead sample-peak guard with a −0.3 dBFS ceiling and 80 ms release. Bypass remains unprocessed. This is not a true-peak limiter.
- Added an independent AU-host regression covering 336 high-input combinations of characters, locations, compression, saturation and test signals. All passed with maximum output −0.30 dBFS.
- Documented current build requirements, local ad-hoc signing, latency behavior and unverified host/OS compatibility.
- The editor, character artwork, AU parameter IDs and saved state format are unchanged.

## 2.1.1
- Replaced the time chooser with clock scrolling and vertical dragging.
- Retained seven base scenes with dynamic lighting (instead of 168 hourly backgrounds).
