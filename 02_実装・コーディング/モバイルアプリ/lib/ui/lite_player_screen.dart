import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/dual_video_controller.dart';
import '../services/sensor_extension_interface.dart';
import '../utils/video_source_helper.dart';
import 'components/jog_wheel_controller.dart';
import 'components/lite_video_player_box.dart';
import 'theme/app_theme.dart';

/// ステップ1専用：超軽量・iCLOO風 1画面/2画面 同期スロー動画プレイヤー
/// ・重い描画/波形処理を分離し、動画再生・スロー/倍速・同期・タイミング合わせに集中
/// ・後からステップ2（描画）とステップ3（センサー）を拡張スロットへ差し込み可能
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

  void _showSpeedDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF121822),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return ListenableBuilder(
          listenable: _controller,
          builder: (_, __) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '⚡ 再生速度コントロール (0.1x〜2.0x)',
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
                  const SizedBox(height: 12),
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
                ],
              ),
            );
          },
        );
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

            // ステップ2（描画）拡張スロット
            final annotationOverlay = widget.annotationExtension?.buildCanvasOverlay(
              positionA: posA,
              positionB: posB,
            );
            final annotationToolbar = widget.annotationExtension?.buildToolbar();

            return Column(
              children: [
                // 1. 極小トップバー (1画面/2画面切替・速度・ジョグ表示・センサー拡張ボタン)
                _buildCompactTopBar(),

                // 2. 動画メインエリア (残りの画面すべてを使用)
                Expanded(
                  child: Stack(
                    children: [
                      // 1画面 or 2画面左右比較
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
                                      onTapSelect: () => _controller.setActiveSlot(VideoSlot.videoA),
                                      onLoadFile: () => _pickAndLoadVideo(VideoSlot.videoA),
                                      onSeek: (d) => _seekSlot(VideoSlot.videoA, d),
                                      onTogglePlaySingle: () =>
                                          _controller.togglePlaySingle(VideoSlot.videoA),
                                      onStepMs: (ms) => _controller.stepSlot(VideoSlot.videoA, ms),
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
                                      onTapSelect: () => _controller.setActiveSlot(VideoSlot.videoB),
                                      onLoadFile: () => _pickAndLoadVideo(VideoSlot.videoB),
                                      onSeek: (d) => _seekSlot(VideoSlot.videoB, d),
                                      onTogglePlaySingle: () =>
                                          _controller.togglePlaySingle(VideoSlot.videoB),
                                      onStepMs: (ms) => _controller.stepSlot(VideoSlot.videoB, ms),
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
                                onTapSelect: () {},
                                onLoadFile: () => _pickAndLoadVideo(VideoSlot.videoA),
                                onSeek: (d) => _seekSlot(VideoSlot.videoA, d),
                                onTogglePlaySingle: () => _controller.playOrPause(),
                                onStepMs: (ms) => _controller.stepSlot(VideoSlot.videoA, ms),
                                sensorExtension: widget.sensorExtension,
                              ),
                      ),

                      // ステップ2拡張スロット（後から図形・テキストを差し込む場所）
                      if (annotationOverlay != null) Positioned.fill(child: annotationOverlay),
                      if (annotationToolbar != null)
                        Positioned(top: 12, right: 8, child: annotationToolbar),

                      // iCLOO風 ジョグダイヤル (右下)
                      if (_showJogWheel)
                        Positioned(
                          right: 12,
                          bottom: 38,
                          child: JogWheelController(
                            onStepMs: _stepFrames,
                            accentColor: _controller.activeSlot == VideoSlot.videoB &&
                                    !_controller.isSyncLocked &&
                                    _isDualMode
                                ? AppTheme.secondary
                                : AppTheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),

                // 3. 最下部：スリムな再生・速度・同期コントロールバー
                _buildBottomPlaybackBar(),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCompactTopBar() {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      color: const Color(0xFF0D1117),
      child: Row(
        children: [
          const Icon(Icons.bolt, size: 16, color: Color(0xFF00E5FF)),
          const SizedBox(width: 4),
          const Text(
            'MotionSync Lite',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
          ),
          const Spacer(),
          // 1画面 / 2画面 切替
          _topChip(
            icon: _isDualMode ? Icons.splitscreen : Icons.crop_landscape,
            label: _isDualMode ? '2画面比較' : '1画面',
            active: _isDualMode,
            onTap: () => setState(() => _isDualMode = !_isDualMode),
          ),
          const SizedBox(width: 6),
          // ジョグダイヤル表示切替
          _topChip(
            icon: Icons.album_outlined,
            label: 'ジョグ',
            active: _showJogWheel,
            onTap: () => setState(() => _showJogWheel = !_showJogWheel),
          ),
          const SizedBox(width: 6),
          // 速度ピッカーボタン
          _topChip(
            icon: Icons.speed,
            label: '${_controller.speedA.toStringAsFixed(2)}x',
            active: (_controller.speedA - 1.0).abs() > 0.05,
            onTap: _showSpeedDialog,
          ),
          // ステップ3拡張ボタン（接続時のみ表示）
          if (widget.sensorExtension != null) ...[
            const SizedBox(width: 6),
            _topChip(
              icon: Icons.show_chart,
              label: 'センサー',
              active: widget.sensorExtension!.hasSensorData,
              onTap: () => widget.sensorExtension!.openImportDialog(context),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomPlaybackBar() {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      color: const Color(0xFF0D1117),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (_isDualMode) ...[
              _pillBtn(
                label: _controller.isSyncLocked ? '🔒 同期中' : '🔓 タイミング調整',
                color: _controller.isSyncLocked
                    ? const Color(0xFF00E676)
                    : const Color(0xFFFF5252),
                onTap: () => _controller.toggleSyncLock(),
              ),
              const SizedBox(width: 6),
            ],
            _pillBtn(label: '◀ 1コマ', onTap: () => _stepFrames(-33)),
            const SizedBox(width: 6),
            _pillBtn(
              label: _controller.isPlaying ? '❚❚ 一時停止' : '▶ 再生',
              color: const Color(0xFF00E5FF),
              filled: true,
              onTap: () => _controller.playOrPause(),
            ),
            const SizedBox(width: 6),
            _pillBtn(label: '1コマ ▶', onTap: () => _stepFrames(33)),
            const SizedBox(width: 10),
            // ワンタップ速度切替 (0.25x / 0.5x / 1.0x / 2.0x)
            for (final sp in [0.25, 0.5, 1.0, 2.0]) ...[
              _speedQuickChip(sp),
              const SizedBox(width: 4),
            ],
            if (_isDualMode && _controller.isSyncLocked) ...[
              const SizedBox(width: 6),
              const Text('B微調整:', style: TextStyle(fontSize: 10, color: Color(0xFFFF7043))),
              const SizedBox(width: 4),
              _pillBtn(
                label: '-0.01s',
                onTap: () => _controller.adjustManualOffset(-0.01),
              ),
              const SizedBox(width: 4),
              _pillBtn(
                label: '+0.01s',
                onTap: () => _controller.adjustManualOffset(0.01),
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF00E5FF).withOpacity(0.18) : Colors.white10,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? const Color(0xFF00E5FF) : Colors.white24,
            width: 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: active ? const Color(0xFF00E5FF) : Colors.white70),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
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
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: filled
              ? (color ?? const Color(0xFF00E5FF))
              : (color != null ? color.withOpacity(0.18) : Colors.white10),
          borderRadius: BorderRadius.circular(16),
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
