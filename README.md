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
  Flutter 3.22.3 · <code>minSdk 21</code> · v1 + v2 签名 · 纯 Dart 抖音 <code>a_bogus</code> 签名 + 匿名登录墙兜底
</p>

---

## 问题背景

上游及社区主线（Flutter 3.29+ / 3.41.9）已将引擎最低 Android 要求提升至 `minSdk = 24`（Android 7.0+）且默认关闭 v1 JAR 签名，导致大量仍在服役的 Android 5.0 / 5.1 / 6.0 电视与盒子（如海尔/YunOS 5.1、小米盒子 3/4、天猫魔盒早期款等）安装时直接报 `INSTALL_FAILED_OLDER_SDK` 或解析包失败。

与此同时，旧版 `tv_v1.3.5` 中的抖音直播接口已失效，而新版本为计算抖音 `a_bogus` 引入了依赖 Dart 3.10 与原生动态库的 `dart_quickjs`，无法在支持 Android 5.1 的 Flutter 3.22 工具链下编译。

## 实现与改动范围

本衍生分支基于上游 [xiaoyaocz/dart_simple_live](https://github.com/xiaoyaocz/dart_simple_live)（`v1.8.6` / `tv_v1.3.5`）切出，仅做以下最小必要改动：

1. **锁定 Android 5.x/6.x 构建基线**：使用 Flutter `3.22.3` + JDK 17，配置 `minSdk 21`、v1 + v2 双签名、统一 Android 插件 `compileSdk 34` / `buildTools 35.0.0`。
2. **移植抖音直播 2026-11 修复**：移植 [June6699/dart_simple_live](https://github.com/June6699/dart_simple_live) 的 `douyin_site.dart`、`platform_identity.dart` 与 `douyin_cookie_helper.dart`，涵盖抖音分区/推荐修复、画质修复以及移动端 `reflow` 接口绕过匿名登录墙（`enter_mode=1`）。
3. **纯 Dart 重写 `a_bogus` 签名（零原生依赖）**：在 `simple_live_core/lib/src/scripts/douyin_sign.dart` 中将 437 行 JS 算法（SM3 + RC4 + 自定义 Base64）完整重写为纯 Dart 实现，移除 `dart_quickjs` 依赖，在固定种子单元测试中与参考 JS 输出 100% 逐字符一致，单次签名耗时 `<1ms`。

## 平台支持现状

实网验证时间：2026-12-13（在海尔 `WATERFALL_T962` / Amlogic T962 / Android 5.1 / 1GB RAM / 32 位 ARM 真机实测）：

| 平台 | 状态 | 说明 |
|---|---|---|
| 抖音直播 | ✅ 可用 | 分类、推荐、房间详情、4 档画质及 FLV/HLS 播放流实测通过（纯 Dart `a_bogus` + `reflow` 兜底） |
| 虎牙直播 | ✅ 可用 | 推荐与开播房间实测通过 |
| 哔哩哔哩直播 | ✅ 可用 | 沿用 `v1.3.5` 原实现 |
| 斗鱼直播 | ⚠️ 未修复 | 2026 新签名需动态执行斗鱼下发混淆 JS，暂未在本零原生依赖分支中适配 |

## 安装与老电视避坑

1. 从本仓库 **Releases** 下载 `SimpleLive-TV-v1.3.5-android5-sdk21.apk` 安装。
2. **必看：老电视（如 Amlogic T962 1GB RAM）播放设置**
   - 推荐在应用设置中**关闭「硬件解码」并开启「兼容模式」**（走 `vo=mediacodec_embed + hwdec=mediacodec` 零拷贝硬解，1080p 原画可流畅硬解）。
   - 默认的 `vo=gpu` 硬解路径在部分老 Amlogic 芯片上易触发 OMX `ion OOM` 或泄漏单实例 `vdec` 解码槽（导致后续切任何模式都被迫退回 1.2GHz CPU 软解而卡顿）；若曾踩中卡顿，**先冷重启一次电视释放 `vdec`**，再直接以「兼容模式」播放即可。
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
- 抖音直播解析与登录墙兜底参考并移植自：[June6699/dart_simple_live](https://github.com/June6699/dart_simple_live)
- 维护者（Android 5.x/6.x 衍生分支）：Reese
- 许可证：遵循上游 **GNU General Public License v3.0 (GPL-3.0)**，详见 [LICENSE](LICENSE)。本项目仅用于学习交流编程技术，严禁用于商业用途。
