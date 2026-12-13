<p align="center">
  <img width="112" src="/assets/logo.png" alt="Simple Live logo">
</p>

<h1 align="center">Simple Live TV — Android 5.x / 6.x Compatibility Fork</h1>

<p align="center">
  <b>English</b> | <a href="README.md">简体中文</a>
</p>

<p align="center">
  Keeping an old 1GB RAM Android 5.1 / 6.0 smart TV alive a little longer (´・ω・`)
</p>

<p align="center">
  Flutter 3.22.3 · <code>minSdk 21</code> · v1 + v2 signing · Pure-Dart Douyin <code>a_bogus</code> signer + mobile reflow fallback
</p>

---

## Background

Upstream and active community builds (Flutter 3.29+ / 3.41.9) raise the minimum Android engine requirement to `minSdk = 24` (Android 7.0+) and disable v1 JAR signing by default. Older Android 5.0 / 5.1 / 6.0 TVs and TV boxes fail installation with `INSTALL_FAILED_OLDER_SDK` or package parsing errors.

Meanwhile, the legacy `tv_v1.3.5` release has broken Douyin Live endpoints, and newer upstream fixes introduce `dart_quickjs` (requiring Dart 3.10 and native shared libraries) to compute Douyin's `a_bogus` signature, which does not build under Flutter 3.22.

## Scope of Changes

Branched from [xiaoyaocz/dart_simple_live](https://github.com/xiaoyaocz/dart_simple_live) (`v1.8.6` / `tv_v1.3.5`) with minimal targeted modifications:

1. **Android 5.x / 6.x build baseline**: Built on Flutter `3.22.3` + JDK 17 with `minSdk 21`, v1 + v2 APK signing, and unified `compileSdk 34` / `buildTools 35.0.0` across Android plugin subprojects.
2. **Backported Douyin Live fixes (2026-11)**: Ported `douyin_site.dart`, `platform_identity.dart`, and `douyin_cookie_helper.dart` from [June6699/dart_simple_live](https://github.com/June6699/dart_simple_live), including category/recommendation parsing, stream quality fixes, and the mobile `reflow` fallback for anonymous login-wall rooms (`enter_mode=1`).
3. **Zero-native pure-Dart `a_bogus` signer**: Rewrote the 437-line JavaScript `getABogus` implementation (SM3 + RC4 + custom Base64) into pure Dart in `simple_live_core/lib/src/scripts/douyin_sign.dart`, removing the `dart_quickjs` dependency. Verified bit-for-bit against the reference JS output in unit tests (`<1ms` per call).

## Platform Status

Verified on live endpoints on 2026-12-13 (tested on Haier `WATERFALL_T962` / Amlogic T962 / Android 5.1 / 1GB RAM / 32-bit ARM):

| Platform | Status | Notes |
|---|---|---|
| Douyin Live | ✅ Working | Categories, recommendations, room details, 4 stream qualities, and FLV/HLS URLs verified (pure-Dart `a_bogus` + `reflow` fallback) |
| Huya Live | ✅ Working | Recommendations and live rooms verified |
| Bilibili Live | ✅ Working | Uses upstream `v1.3.5` implementation |
| Douyu Live | ⚠️ Unfixed | 2026 signing requires executing dynamically served obfuscated JS; not included in this zero-native fork |

## Installation & Known Pitfalls

1. Download `SimpleLive-TV-v1.3.5-android5-sdk21.apk` from **Releases**.
2. **Playback settings for older TVs (e.g., Amlogic T962, 1GB RAM)**:
   - Recommended: **disable standard Hardware Decoding and enable Compatibility Mode** (`vo=mediacodec_embed` + `hwdec=mediacodec` zero-copy hardware decoding, which plays 1080p streams smoothly).
   - The default `vo=gpu` hardware path on older Amlogic SoCs can trigger OMX `ion OOM` or leak the single-instance `vdec` slot in `mediaserver`, forcing all later attempts to fall back to CPU software decoding. If playback stutters after trying default hardware decode, **cold-reboot the TV once to release `vdec`**, then play directly with Compatibility Mode enabled.
3. This APK is signed with a separate release key; uninstall any existing `com.xycz.simple_live_tv` from another source before installing.

## Building from Source

Prerequisites: Flutter `3.22.3` (Dart `3.4.4`), JDK 17, Android SDK (`compileSdk 34`, `build-tools 35.0.0`).

```bash
# Run pure-Dart a_bogus unit tests
cd simple_live_core
dart test test/douyin_sign_test.dart

# Build Android 5.0+ (minSdk 21) TV APK
cd ../simple_live_tv_app
flutter pub get
flutter build apk --release --target-platform android-arm
```

For release signing, configure your local keystore in `simple_live_tv_app/android/key.properties` (ignored by `.gitignore`; never commit keystores or credentials).

## Attribution & License

- Original upstream project: [xiaoyaocz/dart_simple_live](https://github.com/xiaoyaocz/dart_simple_live)
- Douyin Live protocol and login-wall fixes ported from: [June6699/dart_simple_live](https://github.com/June6699/dart_simple_live)
- Android 5.x/6.x compatibility fork maintainer: Reese
- License: **GNU General Public License v3.0 (GPL-3.0)**, see [LICENSE](LICENSE). Provided strictly for technical study and personal non-commercial use.
