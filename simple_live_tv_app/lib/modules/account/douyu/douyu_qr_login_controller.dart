import 'dart:async';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/app/log.dart';
import 'package:simple_live_tv_app/modules/account/bilibili/qr_login_controller.dart';
import 'package:simple_live_tv_app/services/douyu_account_service.dart';

class DouyuQRLoginController extends GetxController {
  final DouyuPassport _passport = DouyuPassport();
  Timer? _timer;
  bool _polling = false;
  bool _closed = false;

  var qrcodeUrl = "".obs;
  Rx<QRStatus> qrStatus = QRStatus.loading.obs;

  @override
  void onInit() {
    loadQRCode();
    super.onInit();
  }

  Future<void> loadQRCode() async {
    _timer?.cancel();
    _polling = false;
    try {
      qrStatus.value = QRStatus.loading;
      final url = await _passport.generateQrCode();
      if (_closed) return;
      qrcodeUrl.value = url;
      qrStatus.value = QRStatus.unscanned;
      _startPoll();
    } catch (e) {
      if (_closed) return;
      Log.logPrint(e);
      SmartDialog.showToast("斗鱼二维码加载失败：$e");
      qrStatus.value = QRStatus.failed;
    }
  }

  void _startPoll() {
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _pollQRStatus(),
    );
  }

  Future<void> _pollQRStatus() async {
    if (_polling || _closed) {
      return;
    }
    _polling = true;
    try {
      final status = await _passport.poll();
      if (_closed) return;
      switch (status) {
        case DouyuQrStatus.waiting:
          break;
        case DouyuQrStatus.scanned:
          qrStatus.value = QRStatus.scanned;
          break;
        case DouyuQrStatus.expired:
          _timer?.cancel();
          qrStatus.value = QRStatus.expired;
          break;
        case DouyuQrStatus.authorized:
          _timer?.cancel();
          SmartDialog.showLoading(msg: "正在获取斗鱼登录凭据...");
          try {
            await DouyuAccountService.instance.applyQrCredentials(_passport);
            SmartDialog.dismiss(status: SmartStatus.loading);
            SmartDialog.showToast("斗鱼登录成功");
            if (!_closed) {
              Get.back();
            }
          } catch (e) {
            SmartDialog.dismiss(status: SmartStatus.loading);
            Log.logPrint(e);
            SmartDialog.showToast("斗鱼登录凭据获取失败：$e");
            qrStatus.value = QRStatus.failed;
          }
          break;
      }
    } catch (e) {
      if (!_closed) {
        Log.logPrint(e);
      }
    } finally {
      _polling = false;
    }
  }

  @override
  void onClose() {
    _closed = true;
    _timer?.cancel();
    _passport.close();
    super.onClose();
  }
}
