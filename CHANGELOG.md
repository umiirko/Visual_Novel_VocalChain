# Changelog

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
