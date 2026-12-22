import 'dart:math';

import 'package:get/get.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/app/constant.dart';
import 'package:simple_live_tv_app/app/log.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/services/local_storage_service.dart';

class DouyuAccountService extends GetxService {
  static DouyuAccountService get instance => Get.find<DouyuAccountService>();

  String cookie = "";
  final hasCookie = false.obs;

  /// 扫码登录获得的续期凭据（LTP0 + dy_did）：播放 Cookie 过期后自动通过 safeAuth 续期
  String ltp0 = "";
  String dyDid = "";

  bool _renewing = false;
  DateTime? _lastRenewFailureAt;
  static const Duration _renewFailureBackoff = Duration(minutes: 5);

  @override
  void onInit() {
    cookie = LocalStorageService.instance
        .getValue(LocalStorageService.kDouyuCookie, "");
    ltp0 = LocalStorageService.instance
        .getValue(LocalStorageService.kDouyuLtp0, "");
    dyDid = LocalStorageService.instance
        .getValue(LocalStorageService.kDouyuPassportDid, "");
    hasCookie.value = cookie.trim().isNotEmpty;
    setSite();
    super.onInit();
  }

  void setSite() {
    final site = Sites.allSites[Constant.kDouyu]?.liveSite;
    if (site is DouyuSite) {
      site.cookie = cookie;
      site.deviceId = _ensureDeviceId();
      site.onCookieExpired = _renewCookie;
    }
  }

  /// 本设备持久化 32 位 hex did：匿名态与签名保持稳定设备身份，不随重启变化
  String _ensureDeviceId() {
    var stored = LocalStorageService.instance
        .getValue(LocalStorageService.kDouyuDeviceId, "");
    if (stored.isEmpty) {
      stored = _generateHexDeviceId();
      LocalStorageService.instance
          .setValue(LocalStorageService.kDouyuDeviceId, stored);
    }
    return stored;
  }

  static String _generateHexDeviceId() {
    var random = Random.secure();
    return List.generate(
      32,
      (i) => random.nextInt(16).toRadixString(16),
    ).join();
  }

  void setCookie(String value, {String? ltp0, String? dyDid}) {
    cookie = value.trim();
    hasCookie.value = cookie.isNotEmpty;
    LocalStorageService.instance
        .setValue(LocalStorageService.kDouyuCookie, cookie);
    if (cookie.isEmpty) {
      this.ltp0 = "";
      this.dyDid = "";
      LocalStorageService.instance
          .setValue(LocalStorageService.kDouyuLtp0, "");
      LocalStorageService.instance
          .setValue(LocalStorageService.kDouyuPassportDid, "");
    } else {
      _storeCredential(
        (ltp0 != null && ltp0.trim().isNotEmpty)
            ? ltp0.trim()
            : DouyuPassport.cookieValue(cookie, "LTP0"),
        LocalStorageService.kDouyuLtp0,
        (v) => this.ltp0 = v,
      );
      _storeCredential(
        (dyDid != null && dyDid.trim().isNotEmpty)
            ? dyDid.trim()
            : DouyuPassport.cookieValue(cookie, "dy_did"),
        LocalStorageService.kDouyuPassportDid,
        (v) => this.dyDid = v,
      );
    }
    setSite();
  }

  void _storeCredential(
    String value,
    String storageKey,
    void Function(String) assign,
  ) {
    if (value.isEmpty) {
      return;
    }
    assign(value);
    LocalStorageService.instance.setValue(storageKey, value);
  }

  void logout() {
    _lastRenewFailureAt = null;
    setCookie("");
  }

  /// 扫码确认成功后保存续期凭据并立即换取播放 Cookie
  Future<void> applyQrCredentials(DouyuPassport session) async {
    _storeCredential(
      session.ltp0,
      LocalStorageService.kDouyuLtp0,
      (v) => ltp0 = v,
    );
    _storeCredential(
      session.did,
      LocalStorageService.kDouyuPassportDid,
      (v) => dyDid = v,
    );
    _lastRenewFailureAt = null;
    final renewed = await DouyuPassport.refreshPlayCookie(
      dyDid: dyDid,
      ltp0: ltp0,
    );
    setCookie(renewed, ltp0: ltp0, dyDid: dyDid);
  }

  Future<String?> _renewCookie() async {
    if (_renewing || ltp0.isEmpty || dyDid.isEmpty) {
      return null;
    }
    final lastFail = _lastRenewFailureAt;
    if (lastFail != null &&
        DateTime.now().difference(lastFail) < _renewFailureBackoff) {
      return null;
    }
    _renewing = true;
    try {
      final renewed = await DouyuPassport.refreshPlayCookie(
        dyDid: dyDid,
        ltp0: ltp0,
      );
      _lastRenewFailureAt = null;
      setCookie(renewed, ltp0: ltp0, dyDid: dyDid);
      Log.i("斗鱼播放 Cookie 自动续期成功");
      return renewed;
    } catch (e) {
      _lastRenewFailureAt = DateTime.now();
      Log.w("斗鱼播放 Cookie 自动续期失败: $e");
      return null;
    } finally {
      _renewing = false;
    }
  }
}
