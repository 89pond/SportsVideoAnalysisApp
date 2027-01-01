import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../services/dual_video_controller.dart';
import '../../services/sensor_extension_interface.dart';
import 'step_repeat_button.dart';

/// ステップ1専用：超軽量動画プレイヤーボックス
/// ・BackdropFilter不使用でGPU負荷ゼロ
/// ・1.0x〜5.0x ピンチズーム対応
/// ・ステップ3（センサー連携）用オーバーレイスロット内蔵
class LiteVideoPlayerBox extends StatefulWidget {
  final VideoSlot slot;
  final String slotTag;
  final Color themeColor;
  final VideoController? videoController;
  final bool hasVideo;
  final String? fileName;
  final Duration position;
  final Duration totalDuration;
  final bool isPlayingAny;
  final bool isPlayingSingle;
  final bool isSyncLocked;
  final bool isActive;
  final bool hideControls;
  final bool hideSeekBar;
  final VoidCallback onTapSelect;
  final VoidCallback onLoadFile;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onTogglePlaySingle;
  final ValueChanged<int> onStepMs;
  final int repeatIntervalMs;
  final SensorExtensionSlot? sensorExtension;

  const LiteVideoPlayerBox({
    super.key,
    required this.slot,
    required this.slotTag,
    required this.themeColor,
    this.videoController,
    required this.hasVideo,
    this.fileName,
    required this.position,
    required this.totalDuration,
    this.isPlayingAny = false,
    this.isPlayingSingle = false,
    this.isSyncLocked = true,
    this.isActive = false,
    this.hideControls = false,
    this.hideSeekBar = false,
    required this.onTapSelect,
    required this.onLoadFile,
    required this.onSeek,
    required this.onTogglePlaySingle,
    required this.onStepMs,
    this.repeatIntervalMs = 120,
    this.sensorExtension,
  });

  @override
  State<LiteVideoPlayerBox> createState() => _LiteVideoPlayerBoxState();
}

class _LiteVideoPlayerBoxState extends State<LiteVideoPlayerBox> {
  bool _showFileName = false;

  String _formatPosition(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final ms = (d.inMilliseconds.remainder(1000) ~/ 10).toString().padLeft(2, '0');
    return '$m:$s.$ms';
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = widget.totalDuration.inMilliseconds > 0
        ? widget.totalDuration.inMilliseconds.toDouble()
        : 10000.0;
    final curMs = widget.position.inMilliseconds.toDouble().clamp(0.0, maxMs);

    final sensorOverlay = widget.sensorExtension?.buildVideoOverlay(
      slotIndex: widget.slot == VideoSlot.videoA ? 0 : 1,
      currentPosition: widget.position,
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => widget.onTapSelect(),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF07090D),
          border: Border.all(
            color: widget.isActive ? widget.themeColor.withOpacity(0.8) : Colors.white12,
            width: widget.isActive ? 1.5 : 1.0,
          ),
        ),
        child: Stack(
          children: [
            // 1. 動画映像本体（1.0x〜5.0x ピンチズーム・パン対応）
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 5.0,
                child: Center(
                  child: widget.hasVideo && widget.videoController != null
                      ? Video(controller: widget.videoController!)
                      : _buildEmptyState(),
                ),
              ),
            ),

            // 2. 左上: ファイル名バッジ（タップで表示・再生中/没入時は非表示）
            if (!widget.isPlayingAny && !widget.hideControls)
              Positioned(
                top: 44,
                left: 8,
                child: GestureDetector(
                  onTap: () {
                    if (!widget.hasVideo) {
                      widget.onLoadFile();
                    } else {
                      setState(() => _showFileName = !_showFileName);
                    }
                  },
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 210),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xBB000000),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: widget.themeColor.withOpacity(0.6)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.folder_open, size: 13, color: widget.themeColor),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _showFileName && widget.fileName != null
                                ? widget.fileName!
                                : (widget.hasVideo
                                    ? '動画${widget.slotTag} (タップで名前)'
                                    : '動画${widget.slotTag}を選択'),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: widget.themeColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // 3. 右上: タイムコード & ファイル変更ボタン
            if (!widget.hideControls)
              Positioned(
                top: 44,
                right: 8,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xAA000000),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _formatPosition(widget.position),
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (!widget.isPlayingAny) ...[
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: widget.onLoadFile,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Color(0xAA000000),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.video_file_outlined, size: 15, color: Colors.white70),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // 4. ステップ3拡張スロット（センサー連携用 - ステップ1では非表示で負荷ゼロ）
            if (sensorOverlay != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 34,
                child: sensorOverlay,
              ),

            // 5. 同期解除時（🔓）の個別操作バー（片方再生・1コマ・±0.01s）
            if (!widget.isSyncLocked && !widget.hideControls)
              Positioned(
                left: 8,
                right: 8,
                bottom: 34,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xDD0F141C),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _miniBtn(
                            label: widget.isPlayingSingle ? '❚❚ 停止' : '▶ 再生',
                            color: widget.themeColor,
                            filled: widget.isPlayingSingle,
                            onTap: widget.onTogglePlaySingle,
                          ),
                          const SizedBox(width: 4),
                          StepRepeatButton(
                            label: '◀ 1コマ',
                            repeatIntervalMs: widget.repeatIntervalMs,
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            fontSize: 10,
                            onStep: () => widget.onStepMs(-33),
                          ),
                          const SizedBox(width: 4),
                          StepRepeatButton(
                            label: '1コマ ▶',
                            repeatIntervalMs: widget.repeatIntervalMs,
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            fontSize: 10,
                            onStep: () => widget.onStepMs(33),
                          ),
                          const SizedBox(width: 4),
                          StepRepeatButton(
                            label: '-0.01s',
                            repeatIntervalMs: widget.repeatIntervalMs,
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            fontSize: 10,
                            onStep: () => widget.onStepMs(-10),
                          ),
                          const SizedBox(width: 4),
                          StepRepeatButton(
                            label: '+0.01s',
                            repeatIntervalMs: widget.repeatIntervalMs,
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            fontSize: 10,
                            onStep: () => widget.onStepMs(10),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // 6. 各動画専用の独立シークバー
            if (!widget.hideSeekBar)
              Positioned(
                left: 8,
                right: 8,
                bottom: 4,
              child: Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: const Color(0xCC0F141C),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(
                  children: [
                    Text(
                      widget.slotTag,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: widget.themeColor,
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderThemeData(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
                          activeTrackColor: widget.themeColor,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: widget.themeColor,
                        ),
                        child: Slider(
                          value: curMs,
                          min: 0.0,
                          max: maxMs,
                          onChanged: (v) => widget.onSeek(Duration(milliseconds: v.round())),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniBtn({
    required String label,
    required VoidCallback onTap,
    Color? color,
    bool filled = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: filled
              ? (color ?? const Color(0xFF00E5FF))
              : (color != null ? color.withOpacity(0.18) : Colors.white10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color ?? Colors.white24, width: 0.8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: filled ? Colors.black : (color ?? Colors.white),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.play_circle_outline, size: 42, color: widget.themeColor.withOpacity(0.55)),
        const SizedBox(height: 8),
        Text(
          '動画${widget.slotTag} を読み込む',
          style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: widget.onLoadFile,
          icon: const Icon(Icons.folder_open, size: 15),
          label: const Text('ファイルを選択'),
          style: OutlinedButton.styleFrom(
            foregroundColor: widget.themeColor,
            side: BorderSide(color: widget.themeColor.withOpacity(0.6)),
            textStyle: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }
}
