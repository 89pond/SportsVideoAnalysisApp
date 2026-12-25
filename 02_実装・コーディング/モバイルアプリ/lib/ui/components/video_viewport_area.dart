import 'package:flutter/material.dart';
import '../../models/view_mode.dart';
import '../../models/drawing_object.dart';
import '../../models/sensor_record.dart';
import '../../models/waveform_series.dart';
import '../../services/dual_video_controller.dart';
import '../theme/app_theme.dart';
import 'annotation_canvas.dart';
import 'video_player_box.dart';

/// 動画表示ビューポートエリア (1画面 / 2画面並列 / 透過ゴースト切替 + 映像上ダイレクト波形 + アノテーション)
class VideoViewportArea extends StatelessWidget {
  final ViewMode viewMode;
  final double ghostOpacity;
  final ValueChanged<double> onGhostOpacityChanged;
  final DrawingToolType activeTool;
  final bool allowDirectSelect;
  final Color strokeColor;
  final double strokeWidth;
  final List<DrawingObject> drawingObjects;
  final String? selectedObjectId;
  final ValueChanged<String?>? onObjectSelected;
  final Function(DrawingObject) onDrawingAdded;
  final Function(DrawingObject)? onDrawingUpdated;
  final Function(Offset)? onTextRequested;
  final Function(Offset)? onTrackRequested;
  final bool showGrid;
  final bool showPlumbLine;

  // 波形オーバーレイ用プロパティ
  final List<SensorRecord> sensorRecords;
  final Set<WaveformSeries> selectedWaveforms;
  final Map<WaveformSeries, Color> seriesColors;
  final String valueTextA;
  final String valueTextB;

  // デュアル動画コントローラープロパティ
  final DualVideoSyncController? controller;
  final Duration? simulatedPosA;
  final Duration? simulatedPosB;
  final Duration simulatedTotal;
  final VoidCallback onLoadVideoA;
  final VoidCallback onLoadVideoB;
  final Function(VideoSlot, Duration) onSeekSlot;
  final Function(VideoSlot) onTogglePlaySingle;
  final Function(VideoSlot, int) onStepSlotMs;

  const VideoViewportArea({
    super.key,
    required this.viewMode,
    required this.ghostOpacity,
    required this.onGhostOpacityChanged,
    required this.activeTool,
    this.allowDirectSelect = false,
    this.strokeColor = Colors.yellow,
    this.strokeWidth = 3.0,
    required this.drawingObjects,
    this.selectedObjectId,
    this.onObjectSelected,
    required this.onDrawingAdded,
    this.onDrawingUpdated,
    this.onTextRequested,
    this.onTrackRequested,
    this.showGrid = false,
    this.showPlumbLine = false,
    this.sensorRecords = const [],
    this.selectedWaveforms = const {},
    this.seriesColors = const {},
    this.valueTextA = '0.00 G',
    this.valueTextB = '0.00 G',
    this.controller,
    this.simulatedPosA,
    this.simulatedPosB,
    this.simulatedTotal = const Duration(seconds: 10),
    required this.onLoadVideoA,
    required this.onLoadVideoB,
    required this.onSeekSlot,
    required this.onTogglePlaySingle,
    required this.onStepSlotMs,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 1. 動画表示レイアウト (下層)
        Positioned.fill(
          child: _buildVideoLayout(context),
        ),

        // 2. 透過ゴーストモード時の不透明度スライダー (右上オーバーレイ)
        if (viewMode == ViewMode.ghostOverlay)
          Positioned(
            top: 10,
            right: 60,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.8),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.accentPurple, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.opacity, size: 14, color: AppTheme.accentPurple),
                  const SizedBox(width: 4),
                  Text(
                    '透過度: ${(ghostOpacity * 100).toInt()}%',
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                  ),
                  SizedBox(
                    width: 100,
                    child: Slider(
                      value: ghostOpacity,
                      min: 0.0,
                      max: 1.0,
                      activeColor: AppTheme.accentPurple,
                      onChanged: onGhostOpacityChanged,
                    ),
                  ),
                ],
              ),
            ),
          ),

        // 3. 最前面: アノテーション・角度計測・選択編集・AI追尾キャンバス
        Positioned.fill(
          child: AnnotationCanvas(
            activeTool: activeTool,
            allowDirectSelect: allowDirectSelect,
            strokeColor: strokeColor,
            strokeWidth: strokeWidth,
            objects: drawingObjects,
            selectedObjectId: selectedObjectId,
            onObjectSelected: onObjectSelected,
            onObjectAdded: onDrawingAdded,
            onObjectUpdated: onDrawingUpdated,
            onTextRequested: onTextRequested,
            onTrackRequested: onTrackRequested,
            currentPositionMs: (controller?.hasVideoA ?? false)
                ? controller!.positionA.inMilliseconds
                : (simulatedPosA?.inMilliseconds ?? 0),
            showGrid: showGrid,
            showPlumbLine: showPlumbLine,
          ),
        ),
      ],
    );
  }

  Widget _buildVideoLayout(BuildContext context) {
    final c = controller;
    final posA = (c?.hasVideoA ?? false) ? c!.positionA : (simulatedPosA ?? Duration.zero);
    final posB = (c?.hasVideoB ?? false) ? c!.positionB : (simulatedPosB ?? Duration.zero);
    final totalDur = (c != null && c.totalDuration > Duration.zero) ? c.totalDuration : simulatedTotal;
    final isPlayingAny = (c?.isPlaying ?? false) || (c?.isPlayingA ?? false) || (c?.isPlayingB ?? false);
    final isSyncLocked = c?.isSyncLocked ?? true;

    final boxA = VideoPlayerBox(
      slot: VideoSlot.videoA,
      slotTag: 'A',
      themeColor: AppTheme.primary,
      videoController: c?.videoControllerA,
      hasVideo: c?.hasVideoA ?? false,
      filePath: c?.fileNameA ?? c?.filePathA,
      position: posA,
      totalDuration: totalDur,
      isPlayingAny: isPlayingAny,
      isPlayingSingle: c?.isPlayingA ?? false,
      isSyncLocked: isSyncLocked,
      isActive: c?.activeSlot == VideoSlot.videoA,
      sensorRecords: sensorRecords,
      selectedWaveforms: selectedWaveforms,
      seriesColors: seriesColors,
      currentValueText: valueTextA,
      onTapSelect: () => c?.setActiveSlot(VideoSlot.videoA),
      onLoadFile: onLoadVideoA,
      onSeek: (d) => onSeekSlot(VideoSlot.videoA, d),
      onTogglePlaySingle: () => onTogglePlaySingle(VideoSlot.videoA),
      onStepMs: (ms) => onStepSlotMs(VideoSlot.videoA, ms),
    );

    final boxB = VideoPlayerBox(
      slot: VideoSlot.videoB,
      slotTag: 'B',
      themeColor: AppTheme.secondary,
      videoController: c?.videoControllerB,
      hasVideo: c?.hasVideoB ?? false,
      filePath: c?.fileNameB ?? c?.filePathB,
      position: posB,
      totalDuration: totalDur,
      isPlayingAny: isPlayingAny,
      isPlayingSingle: c?.isPlayingB ?? false,
      isSyncLocked: isSyncLocked,
      isActive: c?.activeSlot == VideoSlot.videoB,
      sensorRecords: sensorRecords,
      selectedWaveforms: selectedWaveforms,
      seriesColors: seriesColors,
      currentValueText: valueTextB,
      onTapSelect: () => c?.setActiveSlot(VideoSlot.videoB),
      onLoadFile: onLoadVideoB,
      onSeek: (d) => onSeekSlot(VideoSlot.videoB, d),
      onTogglePlaySingle: () => onTogglePlaySingle(VideoSlot.videoB),
      onStepMs: (ms) => onStepSlotMs(VideoSlot.videoB, ms),
    );

    switch (viewMode) {
      case ViewMode.single:
        return boxA;

      case ViewMode.splitHorizontal:
        return Row(
          children: [
            Expanded(child: boxA),
            Container(width: 1.5, color: Colors.white24),
            Expanded(child: boxB),
          ],
        );

      case ViewMode.splitVertical:
        return Column(
          children: [
            Expanded(child: boxA),
            Container(height: 1.5, color: Colors.white24),
            Expanded(child: boxB),
          ],
        );

      case ViewMode.ghostOverlay:
        return Stack(
          children: [
            Positioned.fill(child: boxA),
            Positioned.fill(
              child: Opacity(
                opacity: ghostOpacity,
                child: VideoPlayerBox(
                  slot: VideoSlot.videoB,
                  slotTag: 'B',
                  themeColor: AppTheme.secondary,
                  videoController: c?.videoControllerB,
                  hasVideo: c?.hasVideoB ?? false,
                  filePath: c?.filePathB,
                  position: posB,
                  totalDuration: totalDur,
                  isGhost: true,
                  onTapSelect: () {},
                  onLoadFile: onLoadVideoB,
                  onSeek: (_) {},
                  onTogglePlaySingle: () {},
                  onStepMs: (_) {},
                ),
              ),
            ),
          ],
        );
    }
  }
}
