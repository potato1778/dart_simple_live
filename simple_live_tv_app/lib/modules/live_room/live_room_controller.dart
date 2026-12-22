import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:ns_danmaku/models/danmaku_item.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/app/constant.dart';
import 'package:simple_live_tv_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_tv_app/app/event_bus.dart';
import 'package:simple_live_tv_app/app/log.dart';
import 'package:simple_live_tv_app/app/sites.dart';
import 'package:simple_live_tv_app/app/utils.dart';
import 'package:simple_live_tv_app/models/db/follow_user.dart';
import 'package:simple_live_tv_app/models/db/history.dart';
import 'package:simple_live_tv_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_tv_app/services/db_service.dart';
import 'package:simple_live_tv_app/services/follow_user_service.dart';

class LiveRoomController extends PlayerController with WidgetsBindingObserver {
  final Site pSite;
  final String pRoomId;
  late LiveDanmaku liveDanmaku;
  LiveRoomController({
    required this.pSite,
    required this.pRoomId,
  }) {
    rxSite = pSite.obs;
    rxRoomId = pRoomId.obs;
    liveDanmaku = site.liveSite.getDanmaku();
  }
  final FocusNode focusNode = FocusNode();
  late Rx<Site> rxSite;
  Site get site => rxSite.value;
  late Rx<String> rxRoomId;
  String get roomId => rxRoomId.value;

  Rx<LiveRoomDetail?> detail = Rx<LiveRoomDetail?>(null);
  var online = 0.obs;
  var followed = false.obs;
  var liveStatus = false.obs;

  /// 清晰度数据
  RxList<LivePlayQuality> qualites = RxList<LivePlayQuality>();

  /// 当前清晰度
  var currentQuality = -1;
  var currentQualityInfo = "".obs;

  /// 线路数据
  RxList<String> playUrls = RxList<String>();

  Map<String, String>? playHeaders;

  /// 当前线路
  var currentLineIndex = -1;
  var currentLineInfo = "".obs;

  /// 是否处于后台
  var isBackground = false;

  var datetime = "00:00".obs;
  Timer? _clockTimer;

  void initTimer() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      var now = DateTime.now();
      datetime.value =
          "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
    });
  }

  /// 双击退出Flag
  bool doubleClickExit = false;

  /// 双击退出Timer
  Timer? doubleClickTimer;

  /// 播放恢复与看门狗状态
  bool _roomDisposed = false;
  int _playerGeneration = 0;
  bool _recoveringPlayback = false;
  int _tcpCheckSeq = 0;
  Timer? _playbackWatchdog;
  Duration? _lastWatchdogPosition;
  int _stallSamples = 0;
  int _healthySamples = 0;
  final List<DateTime> _playbackRecoveryTimes = [];
  static const int _maxRecoveriesPerWindow = 6;
  static const Duration _recoveryWindow = Duration(minutes: 5);

  bool get _shouldRefreshUrlsOnPlaybackRetry =>
      site.id == Constant.kDouyu || site.id == Constant.kHuya;

  bool get _playbackRecoveryStormDetected {
    final cutoff = DateTime.now().subtract(_recoveryWindow);
    _playbackRecoveryTimes.removeWhere((t) => t.isBefore(cutoff));
    return _playbackRecoveryTimes.length >= _maxRecoveriesPerWindow;
  }

  void _recordRecoveryAttempt() {
    final now = DateTime.now();
    _playbackRecoveryTimes.add(now);
    _playbackRecoveryTimes.removeWhere(
      (t) => t.isBefore(now.subtract(_recoveryWindow)),
    );
  }

  void _resetPlaybackRecoveryBookkeeping() {
    mediaErrorRetryCount = 0;
    _playbackRecoveryTimes.clear();
    _stallSamples = 0;
    _healthySamples = 0;
    _lastWatchdogPosition = null;
  }

  void _startPlaybackWatchdog() {
    _playbackWatchdog?.cancel();
    _lastWatchdogPosition = null;
    _stallSamples = 0;
    _healthySamples = 0;
    _playbackWatchdog = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_roomDisposed ||
          isBackground ||
          _recoveringPlayback ||
          !liveStatus.value) {
        return;
      }
      if (!player.state.playing || player.state.completed) {
        return;
      }
      final pos = player.state.position;
      final prev = _lastWatchdogPosition;
      _lastWatchdogPosition = pos;
      if (prev == null) {
        return;
      }
      if (pos - prev >= const Duration(seconds: 1)) {
        _stallSamples = 0;
        _healthySamples += 1;
        // 连续稳定播放约 6 秒后，归零断流重试计数（避免累计 2 次后永远不再恢复）
        if (_healthySamples >= 2 && mediaErrorRetryCount > 0) {
          Log.d("播放已稳定，重置断流重试计数");
          mediaErrorRetryCount = 0;
        }
        return;
      }
      _healthySamples = 0;
      _stallSamples += 1;
      final threshold = player.state.buffering ? 10 : 5;
      if (_stallSamples >= threshold) {
        _stallSamples = 0;
        Log.w("检测到直播画面持续停滞，尝试重新拉流恢复");
        unawaited(_handlePlaybackInterruption(fromError: false));
      }
    });
  }

  @override
  void onInit() {
    initTimer();
    showDanmakuState.value = AppSettingsController.instance.danmuEnable.value;
    followed.value = DBService.instance.getFollowExist("${site.id}_$roomId");

    loadData();

    super.onInit();
  }

  void refreshRoom() {
    //messages.clear();
    _resetPlaybackRecoveryBookkeeping();
    _playbackWatchdog?.cancel();
    liveDanmaku.stop();

    loadData();
  }

  /// 初始化弹幕接收事件
  void initDanmau() {
    liveDanmaku.onMessage = onWSMessage;
  }

  /// 接收到WebSocket信息
  void onWSMessage(LiveMessage msg) {
    if (msg.type == LiveMessageType.chat) {
      // 关键词屏蔽检查
      for (var keyword in AppSettingsController.instance.shieldList) {
        Pattern? pattern;
        if (Utils.isRegexFormat(keyword)) {
          String removedSlash = Utils.removeRegexFormat(keyword);
          try {
            pattern = RegExp(removedSlash);
          } catch (e) {
            // should avoid this during add keyword
            Log.d("关键词：$keyword 正则格式错误");
          }
        } else {
          pattern = keyword;
        }
        if (pattern != null && msg.message.contains(pattern)) {
          Log.d("关键词：$keyword\n已屏蔽消息内容：${msg.message}");
          return;
        }
      }

      if (!liveStatus.value || isBackground) {
        return;
      }

      addDanmaku([
        DanmakuItem(
          msg.message,
          color: Color.fromARGB(
            255,
            msg.color.r,
            msg.color.g,
            msg.color.b,
          ),
        ),
      ]);
    } else if (msg.type == LiveMessageType.online) {
      online.value = msg.data;
    } else if (msg.type == LiveMessageType.superChat) {
      //superChats.add(msg.data);
    }
  }

  /// 加载直播间信息
  void loadData() async {
    try {
      SmartDialog.showLoading(msg: "");
      pageLoadding.value = true;
      detail.value = await site.liveSite.getRoomDetail(roomId: roomId);

      addHistory();
      online.value = detail.value!.online;
      liveStatus.value = detail.value!.status || detail.value!.isRecord;
      if (liveStatus.value) {
        getPlayQualites();
      }
      if (detail.value!.isRecord) {
        SmartDialog.showToast("当前主播未开播，正在轮播录像");
      }

      initDanmau();
      liveDanmaku.start(detail.value?.danmakuData);
    } catch (e) {
      SmartDialog.showToast(e.toString());
    } finally {
      SmartDialog.dismiss(status: SmartStatus.loading);
      pageLoadding.value = false;
    }
  }

  /// 初始化播放器
  void getPlayQualites() async {
    qualites.clear();
    currentQuality = -1;
    try {
      var playQualites =
          await site.liveSite.getPlayQualites(detail: detail.value!);

      if (playQualites.isEmpty) {
        SmartDialog.showToast("无法读取播放清晰度");
        return;
      }
      qualites.value = playQualites;
      var qualityLevel = AppSettingsController.instance.qualityLevel.value;
      if (qualityLevel == 2) {
        //最高
        currentQuality = 0;
      } else if (qualityLevel == 0) {
        //最低
        currentQuality = playQualites.length - 1;
      } else {
        //中间值
        int middle = (playQualites.length / 2).floor();
        currentQuality = middle;
      }

      getPlayUrl();
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("无法读取播放清晰度");
    }
  }

  void getPlayUrl() async {
    playUrls.clear();
    currentQualityInfo.value = qualites[currentQuality].quality;
    currentLineInfo.value = "";
    currentLineIndex = -1;
    try {
      var playUrl = await site.liveSite
          .getPlayUrls(detail: detail.value!, quality: qualites[currentQuality]);
      if (playUrl.urls.isEmpty) {
        SmartDialog.showToast("无法读取播放地址");
        return;
      }
      playUrls.value = playUrl.urls;
      playHeaders = playUrl.headers;
      currentLineIndex = 0;
      currentLineInfo.value = "线路${currentLineIndex + 1}";
      //重置错误次数与恢复记账
      _resetPlaybackRecoveryBookkeeping();
      unawaited(setPlayer());
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("无法读取播放地址：$e");
    }
  }

  Future<bool> _reloadPlayUrls({bool silent = false}) async {
    if (_roomDisposed ||
        detail.value == null ||
        currentQuality < 0 ||
        currentQuality >= qualites.length) {
      return false;
    }
    currentQualityInfo.value = qualites[currentQuality].quality;
    final playUrl = await site.liveSite.getPlayUrls(
      detail: detail.value!,
      quality: qualites[currentQuality],
    );
    if (_roomDisposed) {
      return false;
    }
    if (playUrl.urls.isEmpty) {
      if (!silent) {
        SmartDialog.showToast("无法读取播放地址");
      }
      return false;
    }
    playUrls.value = playUrl.urls;
    playHeaders = playUrl.headers;
    if (currentLineIndex < 0) {
      currentLineIndex = 0;
    } else if (currentLineIndex >= playUrls.length) {
      currentLineIndex = playUrls.length - 1;
    }
    currentLineInfo.value = "线路${currentLineIndex + 1}";
    return true;
  }

  void changePlayLine(int index) {
    currentLineIndex = index;
    //重置错误次数
    mediaErrorRetryCount = 0;
    unawaited(setPlayer());
  }

  Future<bool> setPlayer({bool refreshUrls = false}) async {
    final generation = ++_playerGeneration;
    if (refreshUrls) {
      final reloaded = await _reloadPlayUrls(silent: true);
      if (_roomDisposed || generation != _playerGeneration) {
        return true;
      }
      if (!reloaded) {
        return false;
      }
    }
    if (playUrls.isEmpty ||
        currentLineIndex < 0 ||
        currentLineIndex >= playUrls.length) {
      return false;
    }
    currentLineInfo.value = "线路${currentLineIndex + 1}";
    errorMsg.value = "";

    // 先停止旧流并等待 120ms 释放硬件解码器，避免 Amlogic T962 MediaCodec/Surface 竞态
    if (player.state.playing || player.state.playlist.medias.isNotEmpty) {
      try {
        await player.stop();
        await Future.delayed(const Duration(milliseconds: 120));
      } catch (e) {
        Log.d("停止旧流失败: $e");
      }
    }
    if (_roomDisposed || generation != _playerGeneration) {
      return true;
    }

    try {
      await player.open(
        Media(
          playUrls[currentLineIndex],
          httpHeaders: playHeaders,
        ),
      );
    } catch (e) {
      Log.d("打开播放流失败: $e");
      return false;
    }
    if (_roomDisposed || generation != _playerGeneration) {
      return true;
    }

    Log.d("播放链接：${playUrls[currentLineIndex]}");
    _startPlaybackWatchdog();
    return true;
  }

  @override
  void mediaEnd() {
    if (_roomDisposed || _recoveringPlayback) {
      return;
    }
    unawaited(_handlePlaybackInterruption(fromError: false));
  }

  int mediaErrorRetryCount = 0;

  @override
  void mediaError(String error) {
    if (_roomDisposed || _recoveringPlayback) {
      return;
    }
    // media_kit 会把 FFmpeg 的瞬时 [ffmpeg] tcp:... 日志直接抛进 error 流；
    // 开启 stream-lavf-o reconnect 后，瞬断往往在 1~2 秒内已由底层无感续连，
    // 先观察 2 秒位置是否继续前进，避免无谓重开播放器造成“突然重新加载”。
    if (error.toLowerCase().contains('tcp:') &&
        player.state.playing &&
        !player.state.completed) {
      final posBefore = player.state.position;
      final genBefore = _playerGeneration;
      final seq = ++_tcpCheckSeq;
      unawaited(Future.delayed(const Duration(seconds: 2), () {
        if (_roomDisposed ||
            _recoveringPlayback ||
            genBefore != _playerGeneration ||
            seq != _tcpCheckSeq) {
          return;
        }
        if (player.state.playing &&
            !player.state.completed &&
            player.state.position > posBefore) {
          Log.d("底层 TCP 瞬断已自动恢复，跳过重载：$error");
          return;
        }
        unawaited(_handlePlaybackInterruption(fromError: true, error: error));
      }));
      return;
    }

    unawaited(_handlePlaybackInterruption(fromError: true, error: error));
  }

  Future<void> _handlePlaybackInterruption({
    required bool fromError,
    String? error,
  }) async {
    if (_roomDisposed || _recoveringPlayback) {
      return;
    }
    _recoveringPlayback = true;
    try {
      if (mediaErrorRetryCount < 2 && !_playbackRecoveryStormDetected) {
        final attempt = mediaErrorRetryCount + 1;
        Log.d(
          "${fromError ? '播放失败' : '播放结束'}，尝试第$attempt次恢复"
          "${_shouldRefreshUrlsOnPlaybackRetry ? '（重新签名取流）' : ''}",
        );
        if (mediaErrorRetryCount == 1) {
          await Future.delayed(const Duration(seconds: 1));
          if (_roomDisposed) return;
          // 首次重签后同线路立刻再次失败且存在备用线路时，直接切到下一条 CDN 线路
          if (playUrls.length > 1) {
            currentLineIndex = (currentLineIndex + 1) % playUrls.length;
          }
        }
        mediaErrorRetryCount += 1;
        _recordRecoveryAttempt();
        try {
          final ok = await setPlayer(
            refreshUrls: _shouldRefreshUrlsOnPlaybackRetry,
          );
          if (ok) {
            return;
          }
        } catch (e) {
          Log.d("重签恢复异常: $e");
        }
      }

      if (_roomDisposed) return;

      // 当前线路重试耗尽：优先切下一条线路
      if (playUrls.isNotEmpty && currentLineIndex < playUrls.length - 1) {
        changePlayLine(currentLineIndex + 1);
        return;
      }

      // 斗鱼/虎牙末线路耗尽且未触发恢复风暴：回到线路 1 重新签名再试一轮
      if (_shouldRefreshUrlsOnPlaybackRetry &&
          !_playbackRecoveryStormDetected) {
        Log.d("末线路重试耗尽，重新签名再试一轮：${site.id}/$roomId");
        currentLineIndex = 0;
        mediaErrorRetryCount = 0;
        _recordRecoveryAttempt();
        try {
          final ok = await setPlayer(refreshUrls: true);
          if (ok) {
            return;
          }
        } catch (e) {
          Log.d("末线路重签恢复失败: $e");
        }
      }

      if (_roomDisposed) return;
      _playbackWatchdog?.cancel();
      if (fromError) {
        errorMsg.value = "播放失败";
        SmartDialog.showToast("播放失败:${error ?? ''}");
      } else {
        Log.d("播放结束");
        liveStatus.value = false;
      }
    } finally {
      _recoveringPlayback = false;
    }
  }

  /// 添加历史记录
  void addHistory() {
    if (detail.value == null) {
      return;
    }
    var id = "${site.id}_$roomId";
    var history = DBService.instance.getHistory(id);
    if (history != null) {
      history.updateTime = DateTime.now();
    }
    history ??= History(
      id: id,
      roomId: roomId,
      siteId: site.id,
      userName: detail.value?.userName ?? "",
      face: detail.value?.userAvatar ?? "",
      updateTime: DateTime.now(),
    );

    DBService.instance.addOrUpdateHistory(history);
  }

  /// 关注用户
  void followUser() {
    if (detail.value == null) {
      return;
    }
    var id = "${site.id}_$roomId";
    DBService.instance.addFollow(
      FollowUser(
        id: id,
        roomId: roomId,
        siteId: site.id,
        userName: detail.value?.userName ?? "",
        face: detail.value?.userAvatar ?? "",
        addTime: DateTime.now(),
      ),
    );
    followed.value = true;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
    SmartDialog.showToast("已关注");
  }

  /// 取消关注用户
  void removeFollowUser() async {
    if (detail.value == null) {
      return;
    }
    // if (!await Utils.showAlertDialog("确定要取消关注该用户吗？", title: "取消关注")) {
    //   return;
    // }

    var id = "${site.id}_$roomId";
    DBService.instance.deleteFollow(id);
    followed.value = false;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
    SmartDialog.showToast("已取消关注");
  }

  void resetRoom(Site site, String roomId) async {
    if (this.site == site && this.roomId == roomId) {
      return;
    }

    _playerGeneration++;
    _tcpCheckSeq++;
    _playbackWatchdog?.cancel();
    _resetPlaybackRecoveryBookkeeping();

    rxSite.value = site;
    rxRoomId.value = roomId;

    // 清除全部消息
    liveDanmaku.stop();

    danmakuController?.clear();

    // 重新设置LiveDanmaku
    liveDanmaku = site.liveSite.getDanmaku();

    // 停止播放
    await player.stop();

    // 刷新信息
    loadData();
  }

  void nextChannel() {
    //读取正在直播的频道
    var liveChannels = FollowUserService.instance.livingList;
    if (liveChannels.isEmpty) {
      SmartDialog.showToast("没有正在直播的频道");
      return;
    }
    var index = liveChannels
        .indexWhere((element) => element.id == "${site.id}_$roomId");
    // if (index == -1) {
    //   //当前频道不在列表中

    //   return;
    // }
    index += 1;
    if (index >= liveChannels.length) {
      index = 0;
    }
    var nextChannel = liveChannels[index];

    resetRoom(Sites.allSites[nextChannel.siteId]!, nextChannel.roomId);
  }

  void prevChannel() {
    //读取正在直播的频道
    var liveChannels = FollowUserService.instance.livingList;
    if (liveChannels.isEmpty) {
      SmartDialog.showToast("没有正在直播的频道");
      return;
    }
    var index = liveChannels
        .indexWhere((element) => element.id == "${site.id}_$roomId");
    // if (index == -1) {
    //   //当前频道不在列表中

    //   return;
    // }
    index -= 1;
    if (index < 0) {
      index = liveChannels.length - 1;
    }
    var nextChannel = liveChannels[index];

    resetRoom(Sites.allSites[nextChannel.siteId]!, nextChannel.roomId);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.paused) {
      Log.d("进入后台");
      //进入后台，关闭弹幕
      danmakuController?.clear();
      isBackground = true;
    } else
    //返回前台
    if (state == AppLifecycleState.resumed) {
      Log.d("返回前台");
      isBackground = false;
    }
  }

  @override
  void onClose() {
    _roomDisposed = true;
    _playerGeneration++;
    _tcpCheckSeq++;
    _clockTimer?.cancel();
    _playbackWatchdog?.cancel();
    doubleClickTimer?.cancel();
    liveDanmaku.stop();

    danmakuController = null;
    super.onClose();
  }
}
