import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motionsync_analytics/main.dart';
import 'package:motionsync_analytics/models/drawing_object.dart';
import 'package:motionsync_analytics/models/sensor_record.dart';
import 'package:motionsync_analytics/models/view_mode.dart';
import 'package:motionsync_analytics/models/waveform_series.dart';
import 'package:motionsync_analytics/services/ai_tracking_service.dart';
import 'package:motionsync_analytics/services/video_export_service.dart';
import 'package:motionsync_analytics/ui/components/annotation_canvas.dart';
import 'package:motionsync_analytics/ui/components/direct_wave_overlay.dart';
import 'package:motionsync_analytics/ui/components/jog_wheel_controller.dart';
import 'package:motionsync_analytics/ui/components/slender_annotation_bar.dart';

void main() {
  test('MotionSyncApp type compilation check', () {
    const app = MotionSyncApp();
    expect(app, isA<StatelessWidget>());
  });

  testWidgets('SlenderAnnotationBar renders tools and handles collapse/select',
      (WidgetTester tester) async {
    DrawingToolType currentTool = DrawingToolType.circle;
    bool deleted = false;
    bool undone = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: StatefulBuilder(
              builder: (context, setState) {
                return SlenderAnnotationBar(
                  activeTool: currentTool,
                  onToolSelected: (t) => setState(() => currentTool = t),
                  selectedColor: Colors.yellow,
                  onColorChanged: (_) {},
                  strokeWidth: 3.5,
                  onStrokeWidthChanged: (_) {},
                  hasSelection: true,
                  onDeleteSelected: () => deleted = true,
                  onUndo: () => undone = true,
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(find.byIcon(Icons.undo), findsOneWidget);
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.tap(find.byIcon(Icons.undo));
    expect(deleted, isTrue);
    expect(undone, isTrue);

    // 折りたたみトグル
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();
    expect(find.byIcon(Icons.chevron_left), findsOneWidget);
  });

  testWidgets('DirectWaveOverlay and AnnotationCanvas render cleanly',
      (WidgetTester tester) async {
    final records = [
      SensorRecord.fromRaw(
        timestamp: DateTime(2026, 1, 1),
        elapsedMilliseconds: 1000,
        ax: 0.5,
        ay: 0.2,
        az: 1.1,
      ),
    ];

    final objects = <DrawingObject>[
      DrawingObject(
        type: DrawingToolType.text,
        points: const [Offset(50, 50)],
        text: 'ここで前傾キープ',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: DirectWaveOverlay(
                  records: records,
                  currentPosition: const Duration(milliseconds: 1000),
                  selectedSeries: const {WaveformSeries.accelTotal},
                  accentColor: const Color(0xFF00E5FF),
                  currentValueText: '1.22 G',
                ),
              ),
              Positioned.fill(
                child: AnnotationCanvas(
                  activeTool: DrawingToolType.select,
                  objects: objects,
                  selectedObjectId: objects.first.id,
                  onObjectAdded: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('1.22 G'), findsOneWidget);
    expect(find.text('Acc 合成G'), findsOneWidget);
  });

  test('AiTrackingService generates interpolated trajectory across frames', () async {
    final service = AiTrackingService();
    final traj = await service.analyzeAndTrack(
      anchorPoint: const Offset(200, 300),
      anchorTimeMs: 1000,
      totalDurationMs: 2000,
      bodyPart: TrackingTargetBodyPart.ankle,
    );

    expect(traj.isNotEmpty, isTrue);
    expect(traj[1000], equals(const Offset(200, 300)));

    final obj = DrawingObject(
      type: DrawingToolType.aiTracker,
      points: const [Offset(200, 300)],
      targetLabel: TrackingTargetBodyPart.ankle.label,
      trajectoryMs: traj,
    );
    expect(obj.getTrackedPositionAt(1000), equals(const Offset(200, 300)));
    expect(obj.getTrackedPositionAt(1025), isNotNull);
  });

  test('VideoExportService builds FFmpeg dual-view args and completes export', () async {
    final exporter = VideoExportService();
    final res = await exporter.exportFeedbackVideo(
      config: const VideoExportConfig(
        outputFileName: 'feedback_out.mp4',
        resolution: ExportResolution.hd720,
        fps: 60,
        syncOffsetSeconds: 0.15,
        videoAPath: 'a.mp4',
        videoBPath: 'b.mp4',
      ),
      annotationCount: 3,
      waveformCount: 2,
    );

    expect(res.success, isTrue);
    expect(res.outputPath, equals('feedback_out.mp4'));
    expect(res.ffmpegArgs.join(' '), contains('hstack=inputs=2[base];[base][2:v]overlay=0:0[vout]'));
    expect(res.ffmpegArgs, contains('60'));
  });

  testWidgets('JogWheelController renders cleanly without heavy filters',
      (WidgetTester tester) async {
    int steppedMs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: JogWheelController(
              onStepMs: (ms) => steppedMs += ms,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(JogWheelController), findsOneWidget);
    expect(steppedMs, 0);
  });
}
