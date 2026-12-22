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
  Flutter 3.22.3 · <code>minSdk 21</code> · v1 + v2 signing · Zero QuickJS native libs · Douyin / Huya / Douyu / Bilibili all verified on device
</p>

---

## Background

Upstream and active community builds (Flutter 3.29+ / 3.41.9) raise the minimum Android engine requirement to `minSdk = 24` (Android 7.0+) and disable v1 JAR signing by default. Older Android 5.0 / 5.1 / 6.0 TVs and TV boxes fail installation with `INSTALL_FAILED_OLDER_SDK` or package parsing errors.

Meanwhile, the legacy `tv_v1.3.5` release has broken Douyin endpoints, Huya streams drop after ~1 second due to outdated TARS token requests, and Douyu's remote signing endpoint is offline. Newer community fixes rely on `dart_quickjs` (requiring Dart 3.10 and native shared libraries), which does not compile under Flutter 3.22.

## Scope of Changes

Branched from [xiaoyaocz/dart_simple_live](https://github.com/xiaoyaocz/dart_simple_live) (`v1.8.6` / `tv_v1.3.5`) with zero extra native `.so` dependencies and minimal targeted changes:

1. **Android 5.x / 6.x build baseline**: Built on Flutter `3.22.3` + JDK 17 with `minSdk 21`, v1 + v2 APK signing, and unified `compileSdk 34` / `buildTools 35.0.0` across Android plugin subprojects.
2. **Douyin Live fixes + pure-Dart `a_bogus` signer**: Ported `douyin_site.dart`, `platform_identity.dart`, and `douyin_cookie_helper.dart` from [June6699/dart_simple_live](https://github.com/June6699/dart_simple_live) (category/quality fixes + mobile `reflow` fallback for anonymous login-wall rooms). Rewrote the 437-line JavaScript `getABogus` implementation (SM3 + RC4 + custom Base64) into pure Dart in `douyin_sign.dart`, removing `dart_quickjs`. Verified bit-for-bit against the reference JS output (`<1ms` per call).
3. **Huya Live fix (1-second disconnect / black-screen loop)**: Ported `huya_site.dart`, `getCdnTokenEx` TARS protocol models, and updated `HYSDK` User-Agent, fixing CDN-initiated stream termination after ~150ms.
4. **Douyu Live fix (zero-QuickJS built-in Android WebView JS eval + QR login)**: Ported `douyu_site.dart` and `douyu_passport.dart`, wiring `DouyuSign.jsEvaluator` through a lazy-initialized `MethodChannel` in `MainActivity.kt` that evaluates Douyu's dynamic `ub98484234` script via Android's built-in `WebView.evaluateJavascript` — no `libquickjs.so` needed, and zero memory overhead unless Douyu is opened. Added **Settings → Account → Douyu QR Login** with automatic `safeAuth` cookie renewal and a persistent per-device `deviceId` to mitigate ~10-minute anonymous high-quality disconnects.
5. **1GB RAM TV playback defaults & stream recovery**: Disabled standard `vo=gpu` hardware decode by default and enabled **Compatibility Mode** (`vo=mediacodec_embed` + `hwdec=mediacodec` zero-copy hardware decoding); capped `libmpv` forward buffer to `12MB`, backward buffer to `2MB`, `cache-secs=8`, and `profile=fast`. Added `network-timeout=15` and FFmpeg transient TCP reconnect (`stream-lavf-o`), a 2-second grace window for transient `tcp:` errors to avoid unnecessary reloads, clean `player.stop()` before reopening streams, automatic re-signing on Douyu/Huya interruptions, and a playback stall watchdog.

## Platform Status

Verified on live endpoints and real hardware on 2026-12-22 (Haier `WATERFALL_T962` / Amlogic T962 / Android 5.1 / 1GB RAM / 32-bit ARM):

| Platform | Status | Notes |
|---|---|---|
| Douyin Live | ✅ Working | Pure-Dart `a_bogus` + mobile `reflow` fallback; categories, recommendations, 4 qualities, and 1080p streams verified on device |
| Huya Live | ✅ Working | Upgraded to `getCdnTokenEx` TARS + updated `HYSDK` UA; sustained playback without 1-second disconnects |
| Douyu Live | ✅ Working | Lazy-loaded system WebView signing + QR login with auto-renewal + TCP reconnect & re-sign recovery, verified on Android 5.1 |
| Bilibili Live | ✅ Working | Uses upstream `v1.3.5` implementation |

## Installation & Known Pitfalls

1. Download the latest `SimpleLive-TV-v1.3.5-android5.3-sdk21.apk` from **Releases**.
2. **Playback settings for older TVs (e.g., Amlogic T962, 1GB RAM)**:
   - Fresh installs of `v1.3.5-android5.2`+ default to **standard Hardware Decoding OFF + Compatibility Mode ON** (`vo=mediacodec_embed` + `hwdec=mediacodec` zero-copy hardware decoding, smooth at 1080p). If upgrading over an older install, check settings once to confirm.
   - The default `vo=gpu` hardware path on older Amlogic SoCs can trigger OMX `ion OOM` or leak the single-instance `vdec` slot in `mediaserver`, forcing all later attempts to fall back to CPU software decoding. If playback stutters after trying `vo=gpu` hardware decode, **cold-reboot the TV once to release `vdec`**, then play directly with Compatibility Mode enabled.
   - **Douyu tip**: For extended high-quality viewing, sign in via **Settings → Account → Douyu** using the Douyu mobile app QR scanner (credentials stay local and auto-renew) to avoid anonymous ~10-minute disconnects.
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
- Douyin / Huya / Douyu protocol fixes ported from: [June6699/dart_simple_live](https://github.com/June6699/dart_simple_live)
- Android 5.x/6.x compatibility fork maintainer: Reese
- License: **GNU General Public License v3.0 (GPL-3.0)**, see [LICENSE](LICENSE). Provided strictly for technical study and personal non-commercial use.
