import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../models/sensor_record.dart';
import '../../models/waveform_series.dart';
import '../../services/dual_video_controller.dart';
import 'direct_wave_overlay.dart';

/// 個別動画プレイヤーボックス (ピンチズーム・映像上ダイレクト波形・独立シークバー・個別操作対応)
class VideoPlayerBox extends StatefulWidget {
  final VideoSlot slot;
  final String slotTag; // 'A' or 'B'
  final Color themeColor;
  final VideoController? videoController;
  final bool hasVideo;
  final String? filePath;
  final Duration position;
  final Duration totalDuration;
  final bool isPlayingAny;
  final bool isPlayingSingle;
  final bool isSyncLocked;
  final bool isActive;
  final bool isGhost;
  final List<SensorRecord> sensorRecords;
  final Set<WaveformSeries> selectedWaveforms;
  final Map<WaveformSeries, Color> seriesColors;
  final String currentValueText;
  final VoidCallback onTapSelect;
  final VoidCallback onLoadFile;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onTogglePlaySingle;
  final ValueChanged<int> onStepMs;

  const VideoPlayerBox({
    super.key,
    required this.slot,
    required this.slotTag,
    required this.themeColor,
    this.videoController,
    required this.hasVideo,
    this.filePath,
    required this.position,
    required this.totalDuration,
    this.isPlayingAny = false,
    this.isPlayingSingle = false,
    this.isSyncLocked = true,
    this.isActive = false,
    this.isGhost = false,
    this.sensorRecords = const [],
    this.selectedWaveforms = const {},
    this.seriesColors = const {},
    this.currentValueText = '',
    required this.onTapSelect,
    required this.onLoadFile,
    required this.onSeek,
    required this.onTogglePlaySingle,
    required this.onStepMs,
  });

  @override
  State<VideoPlayerBox> createState() => _VideoPlayerBoxState();
}

class _VideoPlayerBoxState extends State<VideoPlayerBox> {
  bool _showFileName = false;

  String _formatPosition(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final ms = (d.inMilliseconds.remainder(1000) ~/ 10).toString().padLeft(2, '0');
    return '$m:$s.$ms';
  }

  String get _displayFileName {
    if (widget.filePath == null || widget.filePath!.isEmpty) {
      return '動画${widget.slotTag}を選択 (タップで読込)';
    }
    return widget.filePath!.split(RegExp(r'[/\\]')).last;
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = widget.totalDuration.inMilliseconds > 0
        ? widget.totalDuration.inMilliseconds.toDouble()
        : 10000.0;
    final curMs = widget.position.inMilliseconds.toDouble().clamp(0.0, maxMs);

    return GestureDetector(
      onTap: widget.onTapSelect,
      child: Container(
        decoration: BoxDecoration(
          color: widget.isGhost ? Colors.transparent : const Color(0xFF0A0D14),
          border: widget.isActive && !widget.isGhost
              ? Border.all(color: widget.themeColor.withOpacity(0.75), width: 1.5)
              : Border.all(color: Colors.white10, width: 1),
        ),
        child: Stack(
          children: [
            // 1. 動画レンダラー (1.0x〜5.0x ピンチズーム・パン内包)
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 5.0,
                child: Center(
                  child: widget.hasVideo && widget.videoController != null
                      ? Video(controller: widget.videoController!)
                      : _buildPlaceholder(context),
                ),
              ),
            ),

            // 2. 左上: タップでファイル名表示するバッジ (再生時は自動フェードアウト)
            if (!widget.isGhost)
              Positioned(
                top: 8,
                left: 8,
                child: IgnorePointer(
                  ignoring: widget.isPlayingAny,
                  child: AnimatedOpacity(
                    opacity: widget.isPlayingAny ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 250),
                    child: GestureDetector(
                      onTap: () {
                        if (!widget.hasVideo) {
                          widget.onLoadFile();
                        } else {
                          setState(() => _showFileName = !_showFileName);
                        }
                      },
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 220),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.72),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: widget.themeColor.withOpacity(0.65)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.folder_open, size: 13, color: widget.themeColor),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                _showFileName || !widget.hasVideo
                                    ? _displayFileName
                                    : '動画${widget.slotTag} (タップでファイル名)',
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
                ),
              ),

            // 3. 右上: タイムコード & ファイル読込アイコン
            if (!widget.isGhost)
              Positioned(
                top: 8,
                right: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedOpacity(
                      opacity: widget.isPlayingAny ? 0.35 : 1.0,
                      duration: const Duration(milliseconds: 250),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.68),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.white24),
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
                    ),
                    const SizedBox(width: 4),
                    if (!widget.isPlayingAny)
                      GestureDetector(
                        onTap: widget.onLoadFile,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.65),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white24),
                          ),
                          child: const Icon(Icons.file_open_outlined, size: 14, color: Colors.white70),
                        ),
                      ),
                  ],
                ),
              ),

            // 4. 映像の上に直接重ねる透過センサー波形オーバーレイ
            if (!widget.isGhost)
              Positioned(
                left: 0,
                right: 0,
                bottom: 34,
                child: DirectWaveOverlay(
                  records: widget.sensorRecords,
                  currentPosition: widget.position,
                  selectedSeries: widget.selectedWaveforms,
                  seriesColors: widget.seriesColors,
                  accentColor: widget.themeColor,
                  currentValueText: widget.currentValueText,
                ),
              ),

            // 5. 同期解除時（🔓）の個別操作バー（片方再生・コマ送り・0.01s微調整）
            if (!widget.isGhost && !widget.isSyncLocked)
              Positioned(
                left: 8,
                right: 8,
                bottom: 38,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F141C).withOpacity(0.92),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _indActionBtn(
                            label: widget.isPlayingSingle ? '❚❚ 停止' : '▶ 再生',
                            color: widget.themeColor,
                            filled: widget.isPlayingSingle,
                            onTap: widget.onTogglePlaySingle,
                          ),
                          const SizedBox(width: 4),
                          _indActionBtn(label: '◀ 1コマ', onTap: () => widget.onStepMs(-33)),
                          const SizedBox(width: 4),
                          _indActionBtn(label: '1コマ ▶', onTap: () => widget.onStepMs(33)),
                          const SizedBox(width: 4),
                          _indActionBtn(label: '-0.01s', onTap: () => widget.onStepMs(-10)),
                          const SizedBox(width: 4),
                          _indActionBtn(label: '+0.01s', onTap: () => widget.onStepMs(10)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // 6. 各動画専用の独立シークバー (最下部)
            if (!widget.isGhost)
              Positioned(
                left: 8,
                right: 8,
                bottom: 6,
                child: Container(
                  height: 26,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F141C).withOpacity(0.86),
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
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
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

  Widget _indActionBtn({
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
              ? (color ?? Colors.cyanAccent)
              : (color != null ? color.withOpacity(0.18) : Colors.white10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: color ?? Colors.white24,
            width: 0.8,
          ),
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

  Widget _buildPlaceholder(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.video_library_outlined,
          size: 36,
          color: widget.themeColor.withOpacity(0.5),
        ),
        const SizedBox(height: 8),
        Text(
          '動画${widget.slotTag} 未読み込み',
          style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: widget.onLoadFile,
          icon: const Icon(Icons.folder_open, size: 15),
          label: const Text('ファイルを選択'),
          style: TextButton.styleFrom(
            foregroundColor: widget.themeColor,
            textStyle: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }
}
