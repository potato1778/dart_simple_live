<p align="center">
  <img width="112" src="/assets/logo.png" alt="Simple Live logo">
</p>

<h1 align="center">Simple Live TV — Android 5.x / 6.x 兼容衍生版</h1>

<p align="center">
  <a href="README.en.md">English</a> | <b>简体中文</b>
</p>

<p align="center">
  给家里那台停留在 Android 5.1 / 6.0、只有 1GB 内存的老电视续一口命 (´・ω・`)
</p>

<p align="center">
  Flutter 3.22.3 · <code>minSdk 21</code> · v1 + v2 签名 · 零 QuickJS 原生依赖 · 抖音 / 虎牙 / 斗鱼 / B站 全平台实机可用
</p>

---

## 问题背景

上游及社区主线（Flutter 3.29+ / 3.41.9）已将引擎最低 Android 要求提升至 `minSdk = 24`（Android 7.0+）且默认关闭 v1 JAR 签名，导致大量仍在服役的 Android 5.0 / 5.1 / 6.0 电视与盒子（如海尔/YunOS 5.1、小米盒子 3/4、天猫魔盒早期款等）安装时直接报 `INSTALL_FAILED_OLDER_SDK` 或解析包失败。

与此同时，旧版 `tv_v1.3.5` 中的抖音接口失效、虎牙老协议播放 1 秒断流、斗鱼远程签名服务已下线；而新版引入了依赖 Dart 3.10 与原生动态库的 `dart_quickjs`，无法在支持 Android 5.1 的 Flutter 3.22 工具链下编译。

## 实现与改动范围

本衍生分支基于上游 [xiaoyaocz/dart_simple_live](https://github.com/xiaoyaocz/dart_simple_live)（`v1.8.6` / `tv_v1.3.5`）切出，保持零额外原生 `.so` 依赖，仅做以下定向改动：

1. **锁定 Android 5.x/6.x 构建基线**：使用 Flutter `3.22.3` + JDK 17，配置 `minSdk 21`、v1 + v2 双签名、统一 Android 插件 `compileSdk 34` / `buildTools 35.0.0`。
2. **抖音直播修复 + 纯 Dart `a_bogus` 签名**：移植 [June6699/dart_simple_live](https://github.com/June6699/dart_simple_live) 的 `douyin_site.dart`、`platform_identity.dart` 与 `douyin_cookie_helper.dart`（含分区/画质修复与移动端 `reflow` 匿名登录墙兜底）；并将 437 行 `getABogus` 算法（SM3 + RC4 + 自定义 Base64）完整重写为纯 Dart `douyin_sign.dart`，移除 `dart_quickjs` 依赖，固定种子单元测试与参考 JS 输出 100% 逐字符一致，单次耗时 `<1ms`。
3. **虎牙直播修复（解决 1 秒黑屏断流）**：移植 `huya_site.dart` 及 `getCdnTokenEx` TARS 协议与新版 `HYSDK` UA，修复旧版 `getCdnTokenInfo` 被虎牙 CDN 在 150ms 左右主动踢断连接导致的循环黑屏问题。
4. **斗鱼直播修复（系统内置 WebView 零原生依赖签名 + 扫码登录）**：移植 `douyu_site.dart` 与 `douyu_passport.dart`；通过 `MainActivity.kt` 中懒加载的 `MethodChannel` 复用 Android 系统自带 `WebView.evaluateJavascript` 执行斗鱼动态 `ub98484234` 加密脚本，无需编译 `libquickjs.so`，平时不看斗鱼零内存占用；新增**设置 → 账号 → 斗鱼扫码登录**与 `safeAuth` 自动续期、本机持久化 `deviceId`，降低匿名高画质 ~10 分钟掐流。
5. **1GB RAM 老电视默认播放调优与断流自愈**：默认关闭易触发 OMX `ion OOM` 的 `vo=gpu` 硬解、默认开启「兼容模式」（`vo=mediacodec_embed` + `hwdec=mediacodec` 零拷贝硬解）；`libmpv` 前向缓冲封顶 `12MB`、后向缓冲压至 `2MB`、`cache-secs=8`、`profile=fast`；增加 `network-timeout=15` 与 FFmpeg 瞬断自动续连（`stream-lavf-o`）、`tcp:` 瞬断 2 秒防误重载观察窗口、断流前 `stop()` 释放硬解槽、斗鱼/虎牙断流自动重新签名取流与看门狗恢复。

## 平台支持现状

实网与真机验证时间：2026-12-22（在海尔 `WATERFALL_T962` / Amlogic T962 / Android 5.1 / 1GB RAM / 32 位 ARM 真机实测）：

| 平台 | 状态 | 说明 |
|---|---|---|
| 抖音直播 | ✅ 可用 | 纯 Dart `a_bogus` + 移动端 `reflow` 兜底，分类/推荐/4 档画质及 1080p 原画真机流畅 |
| 虎牙直播 | ✅ 可用 | 升级 `getCdnTokenEx` TARS 协议与新版 `HYSDK` UA，真机持续播放不黑屏断流 |
| 斗鱼直播 | ✅ 可用 | 懒加载系统 WebView 动态签名 + 扫码登录自动续期 + TCP 瞬断续连与断流重签自愈，真机实测稳定 |
| 哔哩哔哩直播 | ✅ 可用 | 沿用 `v1.3.5` 原实现 |

## 安装与老电视避坑

1. 从本仓库 **Releases** 下载最新的 `SimpleLive-TV-v1.3.5-android5.3-sdk21.apk` 安装。
2. **老电视（如 Amlogic T962 1GB RAM）播放设置**
   - `v1.3.5-android5.2` 起新装默认即为**关闭「硬件解码」+ 开启「兼容模式」**（`vo=mediacodec_embed + hwdec=mediacodec` 零拷贝硬解，1080p 原画流畅）；若从旧版覆盖安装，建议进设置确认一次。
   - 默认的 `vo=gpu` 硬解路径在部分老 Amlogic 芯片上易触发 OMX `ion OOM` 或泄漏单实例 `vdec` 解码槽（导致后续切任何模式都被迫退回 CPU 软解而卡顿）；若曾踩中卡顿，**先冷重启一次电视释放 `vdec`**，再直接以「兼容模式」播放即可。
   - **看斗鱼建议**：如长时间观看高画质，可在「设置 → 账号 → 斗鱼账号」用手机斗鱼 App 扫码登录，凭据仅保存在本机并自动续期，可大幅减少匿名 10 分钟掐流。
3. 本 APK 采用独立构建签名；若设备上装过其他来源的 `com.xycz.simple_live_tv`，需先卸载旧包再安装。

## 本地构建

环境要求：Flutter `3.22.3`（Dart `3.4.4`）、JDK 17、Android SDK（`compileSdk 34`、`build-tools 35.0.0`）。

```bash
# 运行纯 Dart a_bogus 单元测试
cd simple_live_core
dart test test/douyin_sign_test.dart

# 编译 Android 5.0+ (minSdk 21) TV APK
cd ../simple_live_tv_app
flutter pub get
flutter build apk --release --target-platform android-arm
```

如需正式签名，请在 `simple_live_tv_app/android/key.properties` 中配置本地 keystore 路径与凭据（该文件已在 `.gitignore` 中忽略，切勿提交）。

## 上游归属与开源协议

- 原始项目：[xiaoyaocz/dart_simple_live](https://github.com/xiaoyaocz/dart_simple_live)
- 抖音 / 虎牙 / 斗鱼协议与解析修复参考并移植自：[June6699/dart_simple_live](https://github.com/June6699/dart_simple_live)
- 维护者（Android 5.x/6.x 衍生分支）：Reese
- 许可证：遵循上游 **GNU General Public License v3.0 (GPL-3.0)**，详见 [LICENSE](LICENSE)。本项目仅用于学习交流编程技术，严禁用于商业用途。
