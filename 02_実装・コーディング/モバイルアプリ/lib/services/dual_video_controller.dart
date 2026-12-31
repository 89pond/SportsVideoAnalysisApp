import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 制御対象の動画スロット識別子
enum VideoSlot { videoA, videoB }

/// 音声出力モード
enum AudioOutputMode {
  bothOff, // 両方ミュート (同期時デフォルト)
  onlyA,   // 左Aのみ音声ON
  onlyB,   // 右Bのみ音声ON
  bothOn,  // 両方音声ON
}

/// デュアル動画同期コントローラー
class DualVideoSyncController extends ChangeNotifier {
  late final Player playerA;
  late final Player playerB;
  VideoController? videoControllerA;
  VideoController? videoControllerB;

  // 再生状態
  bool _isPlaying = false;
  bool _isPlayingA = false;
  bool _isPlayingB = false;
  double _speedA = 1.0;
  double _speedB = 1.0;
  bool _isSyncLocked = true;
  VideoSlot _activeSlot = VideoSlot.videoA;
  AudioOutputMode _audioMode = AudioOutputMode.bothOff; // 同期時はデフォルトで両方OFF

  // タイムスタンプとオフセット
  Duration _positionA = Duration.zero;
  Duration _positionB = Duration.zero;
  Duration _durationA = Duration.zero;
  Duration _durationB = Duration.zero;
  double _manualOffsetSeconds = 0.0;
  Duration _baseSyncOffset = Duration.zero; // ロック時の (posB - posA)

  String? _filePathA;
  String? _filePathB;
  String? _displayNameA;
  String? _displayNameB;

  StreamSubscription? _posSubA;
  StreamSubscription? _posSubB;
  StreamSubscription? _durSubA;
  StreamSubscription? _durSubB;

  // ゲッター
  bool get isPlaying => _isPlaying;
  bool get isPlayingA => _isPlayingA;
  bool get isPlayingB => _isPlayingB;
  double get playbackSpeed => _speedA;
  double get speedA => _speedA;
  double get speedB => _speedB;
  bool get isSyncLocked => _isSyncLocked;
  VideoSlot get activeSlot => _activeSlot;
  AudioOutputMode get audioMode => _audioMode;
  Duration get positionA => _positionA;
  Duration get positionB => _positionB;
  Duration get durationA => _durationA;
  Duration get durationB => _durationB;
  double get manualOffsetSeconds => _manualOffsetSeconds;
  String? get filePathA => _filePathA;
  String? get filePathB => _filePathB;
  bool get hasVideoA => _filePathA != null;
  bool get hasVideoB => _filePathB != null;

  /// ファイル名のみ抽出 (表示名優先、なければパス区切り文字 / または \ で抽出)
  String? get fileNameA => _displayNameA ?? _filePathA?.split(RegExp(r'[/\\]')).last;
  String? get fileNameB => _displayNameB ?? _filePathB?.split(RegExp(r'[/\\]')).last;

  /// 表示・基準となる代表ポジション（動画A優先）
  Duration get currentPosition => _positionA;
  Duration get totalDuration => _durationA > Duration.zero ? _durationA : _durationB;

  DualVideoSyncController() {
    _initPlayers();
  }

  void _initPlayers() {
    playerA = Player();
    playerB = Player();

    videoControllerA = VideoController(playerA);
    videoControllerB = VideoController(playerB);

    _durSubA = playerA.stream.duration.listen((d) {
      _durationA = d;
      notifyListeners();
    });

    _durSubB = playerB.stream.duration.listen((d) {
      _durationB = d;
      notifyListeners();
    });

    _posSubA = playerA.stream.position.listen((pos) {
      _positionA = pos;
      notifyListeners();
    });

    _posSubB = playerB.stream.position.listen((pos) {
      _positionB = pos;
      notifyListeners();
    });
  }

  /// 動画Aの読み込み
  Future<void> loadVideoA(String path, {String? displayName}) async {
    _filePathA = path;
    _displayNameA = displayName;
    await playerA.open(Media(path), play: false);
    await _applyVolumes();
    notifyListeners();
  }

  /// 動画Bの読み込み
  Future<void> loadVideoB(String path, {String? displayName}) async {
    _filePathB = path;
    _displayNameB = displayName;
    await playerB.open(Media(path), play: false);
    await _applyVolumes();
    notifyListeners();
  }

  /// 音声出力モードの切り替え
  Future<void> setAudioMode(AudioOutputMode mode) async {
    _audioMode = mode;
    await _applyVolumes();
    notifyListeners();
  }

  /// ワンタップ循環切替: 両方OFF -> Aのみ -> Bのみ -> 両方ON
  Future<void> cycleAudioMode() async {
    final next = switch (_audioMode) {
      AudioOutputMode.bothOff => AudioOutputMode.onlyA,
      AudioOutputMode.onlyA => AudioOutputMode.onlyB,
      AudioOutputMode.onlyB => AudioOutputMode.bothOn,
      AudioOutputMode.bothOn => AudioOutputMode.bothOff,
    };
    await setAudioMode(next);
  }

  Future<void> _applyVolumes() async {
    final double volA = (_audioMode == AudioOutputMode.onlyA || _audioMode == AudioOutputMode.bothOn)
        ? 100.0
        : 0.0;
    final double volB = (_audioMode == AudioOutputMode.onlyB || _audioMode == AudioOutputMode.bothOn)
        ? 100.0
        : 0.0;
    try {
      await playerA.setVolume(volA);
      await playerB.setVolume(volB);
    } catch (_) {
      // テスト環境・未初期化時のフォールバック
    }
  }

  /// アクティブ操作対象スロットの切り替え (個別調整時)
  void setActiveSlot(VideoSlot slot) {
    _activeSlot = slot;
    notifyListeners();
  }

  /// 同期ロック / 個別アンロック の切り替え
  Future<void> toggleSyncLock() async {
    _isSyncLocked = !_isSyncLocked;
    if (_isSyncLocked) {
      // ロック時は個別再生をリセットし、現在の時間差を基準オフセットとして固定 + 音声自動ミュート
      _isPlayingA = false;
      _isPlayingB = false;
      _manualOffsetSeconds = 0.0;
      _baseSyncOffset = _positionB - _positionA;
      _audioMode = AudioOutputMode.bothOff;
      await _applyVolumes();
      if (_isPlaying) {
        await playerA.setRate(_speedA);
        await playerB.setRate(_speedA);
        await playerA.play();
        await playerB.play();
      }
    }
    notifyListeners();
  }

  /// 同期リセット
  Future<void> resetSync() async {
    _manualOffsetSeconds = 0.0;
    _baseSyncOffset = Duration.zero;
    if (_isSyncLocked) {
      await _syncPlayerBToA();
    }
    notifyListeners();
  }

  /// 手動オフセット微調整 (±0.01s, ±0.05s)
  void setManualOffset(double offsetSec) {
    _manualOffsetSeconds = offsetSec;
    if (_isSyncLocked) {
      _syncPlayerBToA();
    }
    notifyListeners();
  }

  void adjustManualOffset(double deltaSec) {
    setManualOffset(_manualOffsetSeconds + deltaSec);
  }

  /// 全体 再生 / 一時停止 トグル
  Future<void> playOrPause() async {
    if (_isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  /// 全体再生開始
  Future<void> play() async {
    _isPlaying = true;
    if (_isSyncLocked) {
      _isPlayingA = true;
      _isPlayingB = true;
      await _syncPlayerBToA();
      await playerA.setRate(_speedA);
      await playerB.setRate(_speedA);
      await playerA.play();
      await playerB.play();
    } else {
      _isPlayingA = true;
      _isPlayingB = true;
      await playerA.setRate(_speedA);
      await playerB.setRate(_speedB);
      await playerA.play();
      await playerB.play();
    }
    notifyListeners();
  }

  /// 全体一時停止
  Future<void> pause() async {
    _isPlaying = false;
    _isPlayingA = false;
    _isPlayingB = false;
    await playerA.pause();
    await playerB.pause();
    notifyListeners();
  }

  /// 片方の動画だけを個別再生 / 一時停止 (同期解除時用)
  Future<void> togglePlaySingle(VideoSlot slot) async {
    if (_isSyncLocked) {
      _isSyncLocked = false;
    }
    _isPlaying = false;

    if (slot == VideoSlot.videoA) {
      _isPlayingA = !_isPlayingA;
      if (_isPlayingA) {
        await playerA.setRate(_speedA);
        await playerA.play();
      } else {
        await playerA.pause();
      }
    } else {
      _isPlayingB = !_isPlayingB;
      if (_isPlayingB) {
        await playerB.setRate(_speedB);
        await playerB.play();
      } else {
        await playerB.pause();
      }
    }
    notifyListeners();
  }

  /// 再生速度の変更 (共通: 0.1x〜2.0x)
  Future<void> setSpeed(double speed) async {
    final clamped = speed.clamp(0.1, 2.0);
    _speedA = clamped;
    _speedB = clamped;
    await playerA.setRate(clamped);
    await playerB.setRate(clamped);
    notifyListeners();
  }

  /// スロット別の独立再生速度変更 (0.1x〜2.0x)
  Future<void> setSpeedForSlot(VideoSlot slot, double speed) async {
    final clamped = speed.clamp(0.1, 2.0);
    if (slot == VideoSlot.videoA) {
      _speedA = clamped;
      await playerA.setRate(clamped);
    } else {
      _speedB = clamped;
      await playerB.setRate(clamped);
    }
    notifyListeners();
  }

  /// 1フレームコマ送り (進む)
  Future<void> stepForward({int frameMs = 33}) async {
    await pause();
    if (_isSyncLocked) {
      await seekRelative(frameMs);
    } else {
      await stepSlot(_activeSlot, frameMs);
    }
  }

  /// 1フレームコマ戻し (戻る)
  Future<void> stepBackward({int frameMs = 33}) async {
    await pause();
    if (_isSyncLocked) {
      await seekRelative(-frameMs);
    } else {
      await stepSlot(_activeSlot, -frameMs);
    }
  }

  /// 指定スロットだけをミリ秒単位でコマ送り・微調整 (±10ms / ±33ms)
  Future<void> stepSlot(VideoSlot slot, int deltaMs) async {
    if (slot == VideoSlot.videoA) {
      _isPlayingA = false;
      await playerA.pause();
      final maxMs = _durationA > Duration.zero ? _durationA.inMilliseconds : 1000000;
      final newMs = (_positionA.inMilliseconds + deltaMs).clamp(0, maxMs);
      _positionA = Duration(milliseconds: newMs);
      await playerA.seek(_positionA);
      if (_isSyncLocked) {
        await _syncPlayerBToA();
      }
    } else {
      _isPlayingB = false;
      await playerB.pause();
      final maxMs = _durationB > Duration.zero ? _durationB.inMilliseconds : 1000000;
      final newMs = (_positionB.inMilliseconds + deltaMs).clamp(0, maxMs);
      _positionB = Duration(milliseconds: newMs);
      await playerB.seek(_positionB);
      if (_isSyncLocked) {
        // 同期中にBを動かした場合は手動オフセットを更新
        _manualOffsetSeconds =
            (_positionB.inMilliseconds - _positionA.inMilliseconds - _baseSyncOffset.inMilliseconds) / 1000.0;
      }
    }
    _isPlaying = false;
    notifyListeners();
  }

  /// 指定スロットの絶対シーク (独立シークバー用)
  Future<void> seekSlot(VideoSlot slot, Duration target) async {
    if (slot == VideoSlot.videoA) {
      _positionA = target;
      await playerA.seek(target);
      if (_isSyncLocked) {
        await _syncPlayerBToA();
      }
    } else {
      _positionB = target;
      await playerB.seek(target);
      if (_isSyncLocked) {
        final manualMs = (_manualOffsetSeconds * 1000).round();
        final targetAMs = _positionB.inMilliseconds - _baseSyncOffset.inMilliseconds - manualMs;
        final maxAMs = _durationA > Duration.zero ? _durationA.inMilliseconds : 1000000;
        _positionA = Duration(milliseconds: targetAMs.clamp(0, maxAMs));
        await playerA.seek(_positionA);
      }
    }
    notifyListeners();
  }

  /// 相対シーク
  Future<void> seekRelative(int deltaMs) async {
    final targetA = _positionA + Duration(milliseconds: deltaMs);
    await seek(targetA < Duration.zero ? Duration.zero : targetA);
  }

  /// 絶対シーク (A基準)
  Future<void> seek(Duration targetA) async {
    await seekSlot(VideoSlot.videoA, targetA);
  }

  /// 動画Aの位置に合わせて動画Bをオフセット同期
  Future<void> _syncPlayerBToA() async {
    final manualMs = (_manualOffsetSeconds * 1000).round();
    final targetBMs = _positionA.inMilliseconds + _baseSyncOffset.inMilliseconds + manualMs;
    final clampedBMs = targetBMs.clamp(0, _durationB.inMilliseconds > 0 ? _durationB.inMilliseconds : 1000000);
    _positionB = Duration(milliseconds: clampedBMs);
    await playerB.seek(_positionB);
  }

  @override
  void dispose() {
    _posSubA?.cancel();
    _posSubB?.cancel();
    _durSubA?.cancel();
    _durSubB?.cancel();
    playerA.dispose();
    playerB.dispose();
    super.dispose();
  }
}
