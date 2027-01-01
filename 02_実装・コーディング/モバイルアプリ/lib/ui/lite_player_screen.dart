import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/dual_video_controller.dart';
import '../services/sensor_extension_interface.dart';
import '../utils/video_source_helper.dart';
import 'components/jog_wheel_controller.dart';
import 'components/lite_video_player_box.dart';
import 'components/step_repeat_button.dart';
import 'theme/app_theme.dart';

/// ステップ1専用：超軽量・iCLOO風 1画面/2画面 同期スロー動画プレイヤー（案A：動画100%全画面＋浮遊UI）
class LitePlayerScreen extends StatefulWidget {
  final AnnotationExtensionSlot? annotationExtension;
  final SensorExtensionSlot? sensorExtension;

  const LitePlayerScreen({
    super.key,
    this.annotationExtension,
    this.sensorExtension,
  });

  @override
  State<LitePlayerScreen> createState() => _LitePlayerScreenState();
}

class _LitePlayerScreenState extends State<LitePlayerScreen> {
  late final DualVideoSyncController _controller;

  bool _isDualMode = true; // true: 2画面比較 / false: 1画面再生
  bool _showJogWheel = true;
  bool _hideOverlayUI = false; // 没入モード (上下バー・シークバー・ジョグを隠して動画100%表示)
  bool _peekBottomControls = false; // 没入モード中に画面タップで下部再生メニューのみ表示
  int _stepRepeatIntervalMs = 120; // 長押し連続コマ送り間隔 (33ms〜350ms)

  // 動画未読込時のシミュレーションテスト用位置
  Duration _simPosA = Duration.zero;
  Duration _simPosB = Duration.zero;
  static const Duration _simTotal = Duration(seconds: 10);

  static const List<double> _speedPresets = [0.1, 0.25, 0.5, 1.0, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    _controller = DualVideoSyncController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickAndLoadVideo(VideoSlot slot) async {
    try {
      final file = await FilePicker.pickFile(type: FileType.video);
      if (file == null) return;

      final bytes = kIsWeb ? await file.readAsBytes() : null;
      final uri = createPlayableVideoUri(
        path: kIsWeb ? file.uri.toString() : file.path,
        bytes: bytes,
        extension: file.extension,
      );

      if (uri != null && uri.isNotEmpty) {
        if (slot == VideoSlot.videoA) {
          await _controller.loadVideoA(uri, displayName: file.name);
        } else {
          await _controller.loadVideoB(uri, displayName: file.name);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('動画読み込みエラー: $e')),
        );
      }
    }
  }

  void _stepSingleSlot(VideoSlot slot, int deltaMs) {
    if (_controller.hasVideoA || _controller.hasVideoB) {
      _controller.stepSlot(slot, deltaMs);
    } else {
      setState(() {
        if (slot == VideoSlot.videoA) {
          final nextA = (_simPosA.inMilliseconds + deltaMs).clamp(0, _simTotal.inMilliseconds);
          _simPosA = Duration(milliseconds: nextA);
          if (_controller.isSyncLocked) {
            final nextB = (_simPosB.inMilliseconds + deltaMs).clamp(0, _simTotal.inMilliseconds);
            _simPosB = Duration(milliseconds: nextB);
          }
        } else {
          final nextB = (_simPosB.inMilliseconds + deltaMs).clamp(0, _simTotal.inMilliseconds);
          _simPosB = Duration(milliseconds: nextB);
        }
      });
    }
  }

  void _stepFrames(int deltaMs) {
    if (_controller.hasVideoA || _controller.hasVideoB) {
      if (_controller.isSyncLocked || !_isDualMode) {
        if (deltaMs > 0) {
          _controller.stepForward(frameMs: deltaMs);
        } else {
          _controller.stepBackward(frameMs: -deltaMs);
        }
      } else {
        _controller.stepSlot(_controller.activeSlot, deltaMs);
      }
    } else {
      setState(() {
        if (_controller.isSyncLocked || !_isDualMode || _controller.activeSlot == VideoSlot.videoA) {
          _simPosA = Duration(
            milliseconds: (_simPosA.inMilliseconds + deltaMs).clamp(0, _simTotal.inMilliseconds),
          );
        }
        if ((_isDualMode && _controller.isSyncLocked) ||
            (_isDualMode && !_controller.isSyncLocked && _controller.activeSlot == VideoSlot.videoB)) {
          _simPosB = Duration(
            milliseconds: (_simPosB.inMilliseconds + deltaMs).clamp(0, _simTotal.inMilliseconds),
          );
        }
      });
    }
  }

  void _seekSlot(VideoSlot slot, Duration target) {
    if (_controller.hasVideoA || _controller.hasVideoB) {
      _controller.seekSlot(slot, target);
    } else {
      setState(() {
        if (slot == VideoSlot.videoA) {
          _simPosA = target;
          if (_controller.isSyncLocked) _simPosB = target;
        } else {
          _simPosB = target;
          if (_controller.isSyncLocked) _simPosA = target;
        }
      });
    }
  }

  void _selectControlTarget({required bool lockSync, VideoSlot? slot}) {
    if (lockSync) {
      if (!_controller.isSyncLocked) {
        _controller.toggleSyncLock();
      }
    } else {
      if (_controller.isSyncLocked) {
        _controller.toggleSyncLock();
      }
      if (slot != null) {
        _controller.setActiveSlot(slot);
      }
    }
  }

  String _audioLabel(AudioOutputMode mode) {
    return switch (mode) {
      AudioOutputMode.bothOff => '音声OFF',
      AudioOutputMode.onlyA => '左A音声',
      AudioOutputMode.onlyB => '右B音声',
      AudioOutputMode.bothOn => '両方音声',
    };
  }

  IconData _audioIcon(AudioOutputMode mode) {
    return mode == AudioOutputMode.bothOff ? Icons.volume_off : Icons.volume_up;
  }

  void _showSpeedDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF121822),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (_, setModalState) {
            return ListenableBuilder(
              listenable: _controller,
              builder: (_, __) {
                final double fpsApprox = 1000.0 / _stepRepeatIntervalMs;
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '⚡ 再生速度・コマ送り速度設定',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF00E5FF)),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _speedPresets.map((sp) {
                          final active = (_controller.speedA - sp).abs() < 0.02;
                          return ChoiceChip(
                            label: Text('${sp}x', style: const TextStyle(fontSize: 11)),
                            selected: active,
                            selectedColor: const Color(0xFF00E5FF),
                            labelStyle: TextStyle(
                              color: active ? Colors.black : Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                            onSelected: (_) => _controller.setSpeed(sp),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '動画A 速度: ${_controller.speedA.toStringAsFixed(2)}x',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF00E5FF)),
                      ),
                      Slider(
                        value: _controller.speedA,
                        min: 0.1,
                        max: 2.0,
                        divisions: 38,
                        activeColor: const Color(0xFF00E5FF),
                        onChanged: (v) => _controller.setSpeedForSlot(VideoSlot.videoA, v),
                      ),
                      if (_isDualMode) ...[
                        Text(
                          '動画B 速度: ${_controller.speedB.toStringAsFixed(2)}x',
                          style: const TextStyle(fontSize: 12, color: Color(0xFFFF7043)),
                        ),
                        Slider(
                          value: _controller.speedB,
                          min: 0.1,
                          max: 2.0,
                          divisions: 38,
                          activeColor: const Color(0xFFFF7043),
                          onChanged: (v) => _controller.setSpeedForSlot(VideoSlot.videoB, v),
                        ),
                      ],
                      const Divider(color: Colors.white12),
                      Text(
                        '長押し1コマ連続送り速度: 約${fpsApprox.toStringAsFixed(0)}コマ/秒 (${_stepRepeatIntervalMs}ms間隔)',
                        style: const TextStyle(fontSize: 12, color: Colors.amberAccent, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: [
                          _repeatPresetChip('超高速', 33, setModalState),
                          _repeatPresetChip('速い', 60, setModalState),
                          _repeatPresetChip('標準', 120, setModalState),
                          _repeatPresetChip('ゆっくり', 250, setModalState),
                        ],
                      ),
                      Slider(
                        value: _stepRepeatIntervalMs.toDouble(),
                        min: 33,
                        max: 350,
                        activeColor: Colors.amberAccent,
                        onChanged: (v) {
                          setState(() => _stepRepeatIntervalMs = v.round());
                          setModalState(() {});
                        },
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _repeatPresetChip(String label, int ms, StateSetter setModalState) {
    final active = (_stepRepeatIntervalMs - ms).abs() <= 10;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: active,
      selectedColor: Colors.amberAccent,
      labelStyle: TextStyle(
        color: active ? Colors.black : Colors.white,
        fontWeight: FontWeight.bold,
      ),
      onSelected: (_) {
        setState(() => _stepRepeatIntervalMs = ms);
        setModalState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF05070A),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final posA = _controller.hasVideoA ? _controller.positionA : _simPosA;
            final posB = _controller.hasVideoB ? _controller.positionB : _simPosB;
            final totalDur = _controller.totalDuration > Duration.zero
                ? _controller.totalDuration
                : _simTotal;
            final isPlayingAny = _controller.isPlaying || _controller.isPlayingA || _controller.isPlayingB;

            final annotationOverlay = widget.annotationExtension?.buildCanvasOverlay(
              positionA: posA,
              positionB: posB,
            );
            final annotationToolbar = widget.annotationExtension?.buildToolbar();

            final Color jogAccent = (!_isDualMode || _controller.isSyncLocked)
                ? AppTheme.primary
                : (_controller.activeSlot == VideoSlot.videoB
                    ? AppTheme.secondary
                    : AppTheme.primary);

            final bool showBottomArea = !_hideOverlayUI || _peekBottomControls;

            // 案A: 動画を画面縦横100%に広げ、すべてのUIを必要な時だけ上に浮かせる
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _hideOverlayUI
                  ? () => setState(() => _peekBottomControls = !_peekBottomControls)
                  : null,
              child: Stack(
                children: [
                  // 1. 動画ビューポート 100%フルスクリーン
                  Positioned.fill(
                    child: _isDualMode
                        ? Row(
                            children: [
                              Expanded(
                                child: LiteVideoPlayerBox(
                                  slot: VideoSlot.videoA,
                                  slotTag: 'A',
                                  themeColor: AppTheme.primary,
                                  videoController: _controller.videoControllerA,
                                  hasVideo: _controller.hasVideoA,
                                  fileName: _controller.fileNameA,
                                  position: posA,
                                  totalDuration: totalDur,
                                  isPlayingAny: isPlayingAny,
                                  isPlayingSingle: _controller.isPlayingA,
                                  isSyncLocked: _controller.isSyncLocked,
                                  isActive: _controller.activeSlot == VideoSlot.videoA,
                                  hideControls: _hideOverlayUI,
                                  hideSeekBar: !showBottomArea,
                                  repeatIntervalMs: _stepRepeatIntervalMs,
                                  onTapSelect: () => _controller.setActiveSlot(VideoSlot.videoA),
                                  onLoadFile: () => _pickAndLoadVideo(VideoSlot.videoA),
                                  onSeek: (d) => _seekSlot(VideoSlot.videoA, d),
                                  onTogglePlaySingle: () =>
                                      _controller.togglePlaySingle(VideoSlot.videoA),
                                  onStepMs: (ms) => _stepSingleSlot(VideoSlot.videoA, ms),
                                  sensorExtension: widget.sensorExtension,
                                ),
                              ),
                              Container(width: 1.5, color: Colors.white24),
                              Expanded(
                                child: LiteVideoPlayerBox(
                                  slot: VideoSlot.videoB,
                                  slotTag: 'B',
                                  themeColor: AppTheme.secondary,
                                  videoController: _controller.videoControllerB,
                                  hasVideo: _controller.hasVideoB,
                                  fileName: _controller.fileNameB,
                                  position: posB,
                                  totalDuration: totalDur,
                                  isPlayingAny: isPlayingAny,
                                  isPlayingSingle: _controller.isPlayingB,
                                  isSyncLocked: _controller.isSyncLocked,
                                  isActive: _controller.activeSlot == VideoSlot.videoB,
                                  hideControls: _hideOverlayUI,
                                  hideSeekBar: !showBottomArea,
                                  repeatIntervalMs: _stepRepeatIntervalMs,
                                  onTapSelect: () => _controller.setActiveSlot(VideoSlot.videoB),
                                  onLoadFile: () => _pickAndLoadVideo(VideoSlot.videoB),
                                  onSeek: (d) => _seekSlot(VideoSlot.videoB, d),
                                  onTogglePlaySingle: () =>
                                      _controller.togglePlaySingle(VideoSlot.videoB),
                                  onStepMs: (ms) => _stepSingleSlot(VideoSlot.videoB, ms),
                                  sensorExtension: widget.sensorExtension,
                                ),
                              ),
                            ],
                          )
                        : LiteVideoPlayerBox(
                            slot: VideoSlot.videoA,
                            slotTag: 'A',
                            themeColor: AppTheme.primary,
                            videoController: _controller.videoControllerA,
                            hasVideo: _controller.hasVideoA,
                            fileName: _controller.fileNameA,
                            position: posA,
                            totalDuration: totalDur,
                            isPlayingAny: isPlayingAny,
                            isPlayingSingle: _controller.isPlayingA,
                            isSyncLocked: true,
                            isActive: true,
                            hideControls: _hideOverlayUI,
                            hideSeekBar: !showBottomArea,
                            repeatIntervalMs: _stepRepeatIntervalMs,
                            onTapSelect: () {},
                            onLoadFile: () => _pickAndLoadVideo(VideoSlot.videoA),
                            onSeek: (d) => _seekSlot(VideoSlot.videoA, d),
                            onTogglePlaySingle: () => _controller.playOrPause(),
                            onStepMs: (ms) => _stepSingleSlot(VideoSlot.videoA, ms),
                            sensorExtension: widget.sensorExtension,
                          ),
                  ),

                  // ステップ2拡張スロット
                  if (annotationOverlay != null) Positioned.fill(child: annotationOverlay),
                  if (annotationToolbar != null && !_hideOverlayUI)
                    Positioned(top: 48, right: 8, child: annotationToolbar),

                  // 2. 浮遊トップバー (UI表示時のみ)
                  if (!_hideOverlayUI)
                    Positioned(
                      top: 6,
                      left: 8,
                      right: 8,
                      child: _buildFloatingTopBar(),
                    ),

                  // 3. 没入モード中の復元ボタン（画面右上に小さな半透明アイコンのみ残す）
                  if (_hideOverlayUI)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _hideOverlayUI = false;
                          _peekBottomControls = false;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0x99000000),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white30),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.visibility, size: 14, color: Color(0xFF00E5FF)),
                              SizedBox(width: 4),
                              Text('全UI表示', style: TextStyle(fontSize: 10, color: Colors.white)),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // 4. iCLOO風 ジョグダイヤル + [同期 / 左A / 右B] 切替
                  if (_showJogWheel && !_hideOverlayUI)
                    Positioned(
                      right: 12,
                      bottom: 80,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isDualMode)
                            Container(
                              margin: const EdgeInsets.only(bottom: 5),
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: const Color(0xDD0D1117),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _jogTargetBtn(
                                    label: '同期',
                                    active: _controller.isSyncLocked,
                                    color: const Color(0xFF00E676),
                                    onTap: () => _selectControlTarget(lockSync: true),
                                  ),
                                  _jogTargetBtn(
                                    label: '左A',
                                    active: !_controller.isSyncLocked &&
                                        _controller.activeSlot == VideoSlot.videoA,
                                    color: AppTheme.primary,
                                    onTap: () => _selectControlTarget(
                                      lockSync: false,
                                      slot: VideoSlot.videoA,
                                    ),
                                  ),
                                  _jogTargetBtn(
                                    label: '右B',
                                    active: !_controller.isSyncLocked &&
                                        _controller.activeSlot == VideoSlot.videoB,
                                    color: AppTheme.secondary,
                                    onTap: () => _selectControlTarget(
                                      lockSync: false,
                                      slot: VideoSlot.videoB,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          JogWheelController(
                            onStepMs: _stepFrames,
                            accentColor: jogAccent,
                          ),
                        ],
                      ),
                    ),

                  // 5. 浮遊ボトム再生コントロールバー (通常時、またはUI隠し中に画面タップで出現)
                  if (showBottomArea)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 34,
                      child: Center(
                        child: _buildFloatingBottomBar(),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _jogTargetBtn({
    required String label,
    required bool active,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: active ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.bold,
            color: active ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingTopBar() {
    final audioMode = _controller.audioMode;
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xBB0D1117),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colors.white12),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            const Icon(Icons.bolt, size: 15, color: Color(0xFF00E5FF)),
            const SizedBox(width: 4),
            const Text(
              'MotionSync',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
            ),
            const SizedBox(width: 8),
            _topChip(
              icon: _isDualMode ? Icons.splitscreen : Icons.crop_landscape,
              label: _isDualMode ? '2画面' : '1画面',
              active: _isDualMode,
              onTap: () => setState(() => _isDualMode = !_isDualMode),
            ),
            const SizedBox(width: 5),
            // 音声ON/OFF 循環切替ボタン (同期時は自動で音声OFF)
            _topChip(
              icon: _audioIcon(audioMode),
              label: _audioLabel(audioMode),
              active: audioMode != AudioOutputMode.bothOff,
              onTap: () => _controller.cycleAudioMode(),
            ),
            const SizedBox(width: 5),
            _topChip(
              icon: Icons.album_outlined,
              label: 'ジョグ',
              active: _showJogWheel,
              onTap: () => setState(() => _showJogWheel = !_showJogWheel),
            ),
            const SizedBox(width: 5),
            _topChip(
              icon: Icons.speed,
              label: '${_controller.speedA.toStringAsFixed(2)}x',
              active: (_controller.speedA - 1.0).abs() > 0.05,
              onTap: _showSpeedDialog,
            ),
            const SizedBox(width: 5),
            // 全画面没入トグル (UIを隠して動画100%表示)
            _topChip(
              icon: Icons.visibility_off,
              label: 'UI隠す',
              active: false,
              onTap: () => setState(() {
                _hideOverlayUI = true;
                _peekBottomControls = false;
              }),
            ),
            if (widget.sensorExtension != null) ...[
              const SizedBox(width: 5),
              _topChip(
                icon: Icons.show_chart,
                label: 'センサー',
                active: widget.sensorExtension!.hasSensorData,
                onTap: () => widget.sensorExtension!.openImportDialog(context),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingBottomBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xCC0D1117),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white24),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_isDualMode) ...[
              _pillBtn(
                label: _controller.isSyncLocked ? '🔒 同期中' : '🔓 タイミング',
                color: _controller.isSyncLocked
                    ? const Color(0xFF00E676)
                    : const Color(0xFFFF5252),
                onTap: () => _controller.toggleSyncLock(),
              ),
              const SizedBox(width: 5),
            ],
            StepRepeatButton(
              label: '◀ 1コマ',
              repeatIntervalMs: _stepRepeatIntervalMs,
              onStep: () => _stepFrames(-33),
            ),
            const SizedBox(width: 5),
            _pillBtn(
              label: _controller.isPlaying ? '❚❚ 停止' : '▶ 再生',
              color: const Color(0xFF00E5FF),
              filled: true,
              onTap: () => _controller.playOrPause(),
            ),
            const SizedBox(width: 5),
            StepRepeatButton(
              label: '1コマ ▶',
              repeatIntervalMs: _stepRepeatIntervalMs,
              onStep: () => _stepFrames(33),
            ),
            const SizedBox(width: 8),
            for (final sp in [0.25, 0.5, 1.0, 2.0]) ...[
              _speedQuickChip(sp),
              const SizedBox(width: 3),
            ],
            if (_isDualMode && _controller.isSyncLocked) ...[
              const SizedBox(width: 5),
              StepRepeatButton(
                label: 'B-0.01',
                repeatIntervalMs: _stepRepeatIntervalMs,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                fontSize: 10,
                onStep: () => _controller.adjustManualOffset(-0.01),
              ),
              const SizedBox(width: 3),
              StepRepeatButton(
                label: 'B+0.01',
                repeatIntervalMs: _stepRepeatIntervalMs,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                fontSize: 10,
                onStep: () => _controller.adjustManualOffset(0.01),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _topChip({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF00E5FF).withOpacity(0.18) : Colors.white10,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? const Color(0xFF00E5FF) : Colors.white24,
            width: 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: active ? const Color(0xFF00E5FF) : Colors.white70),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: active ? const Color(0xFF00E5FF) : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _speedQuickChip(double sp) {
    final active = (_controller.speedA - sp).abs() < 0.02;
    return GestureDetector(
      onTap: () => _controller.setSpeed(sp),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF00E5FF) : Colors.white10,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '${sp}x',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: active ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }

  Widget _pillBtn({
    required String label,
    required VoidCallback onTap,
    Color? color,
    bool filled = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: filled
              ? (color ?? const Color(0xFF00E5FF))
              : (color != null ? color.withOpacity(0.18) : Colors.white10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color ?? Colors.white24),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: filled ? Colors.black : (color ?? Colors.white),
          ),
        ),
      ),
    );
  }
}
