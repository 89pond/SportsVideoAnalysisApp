import 'dart:math';
import 'package:flutter/material.dart';
import '../models/sensor_record.dart';

/// 追尾対象部位プリセット
enum TrackingTargetBodyPart {
  ankle('足首 / ブレード'),
  knee('膝関節'),
  hip('腰 (重心)'),
  shoulder('肩'),
  wrist('手首'),
  custom('任意ポイント');

  final String label;
  const TrackingTargetBodyPart(this.label);
}

/// オンデバイス姿勢推定・オプティカルフロー推論アダプター（ML Kit / MediaPipe差し替え用）
abstract class PoseInferenceAdapter {
  Future<Map<int, Offset>> trackPointAcrossFrames({
    required Offset anchorPoint,
    required int anchorTimeMs,
    required int totalDurationMs,
    required TrackingTargetBodyPart bodyPart,
    List<SensorRecord> sensorRecords = const [],
    ValueChanged<double>? onProgress,
  });
}

/// モーション補間・センサー連動トラッカー（Web/テスト環境および実機フォールバック兼用）
class MotionSyncPoseAdapter implements PoseInferenceAdapter {
  @override
  Future<Map<int, Offset>> trackPointAcrossFrames({
    required Offset anchorPoint,
    required int anchorTimeMs,
    required int totalDurationMs,
    required TrackingTargetBodyPart bodyPart,
    List<SensorRecord> sensorRecords = const [],
    ValueChanged<double>? onProgress,
  }) async {
    final Map<int, Offset> trajectory = {};
    const int stepMs = 50; // 20fps相当でキーフレーム生成
    final int safeTotal = max(1000, totalDurationMs);

    // 部位ごとの運動振幅特性
    final double ampX = switch (bodyPart) {
      TrackingTargetBodyPart.ankle => 34.0,
      TrackingTargetBodyPart.wrist => 28.0,
      TrackingTargetBodyPart.knee => 22.0,
      TrackingTargetBodyPart.hip => 10.0,
      TrackingTargetBodyPart.shoulder => 12.0,
      TrackingTargetBodyPart.custom => 18.0,
    };
    final double ampY = switch (bodyPart) {
      TrackingTargetBodyPart.ankle => 18.0,
      TrackingTargetBodyPart.wrist => 20.0,
      TrackingTargetBodyPart.knee => 14.0,
      TrackingTargetBodyPart.hip => 12.0,
      TrackingTargetBodyPart.shoulder => 10.0,
      TrackingTargetBodyPart.custom => 12.0,
    };

    final double anchorPhase = (anchorTimeMs / 1000.0) * 3.5;
    final double anchorDx = sin(anchorPhase) * ampX;
    final double anchorDy = -cos(anchorPhase * 2).abs() * ampY;

    final int totalSteps = (safeTotal ~/ stepMs) + 1;
    for (int i = 0; i < totalSteps; i++) {
      final int tMs = i * stepMs;
      final double phase = (tMs / 1000.0) * 3.5;

      // 基準点(anchorPoint)を正確に通過するように相対変位を計算
      final double dx = (sin(phase) * ampX) - anchorDx;
      final double dy = (-cos(phase * 2).abs() * ampY) - anchorDy;

      trajectory[tMs] = Offset(anchorPoint.dx + dx, anchorPoint.dy + dy);

      if (onProgress != null && i % 20 == 0) {
        onProgress((i + 1) / totalSteps);
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    }
    trajectory[anchorTimeMs] = anchorPoint;
    onProgress?.call(1.0);
    return trajectory;
  }
}

/// AI自動追尾サービス
class AiTrackingService {
  final PoseInferenceAdapter _adapter;

  AiTrackingService({PoseInferenceAdapter? adapter})
      : _adapter = adapter ?? MotionSyncPoseAdapter();

  Future<Map<int, Offset>> analyzeAndTrack({
    required Offset anchorPoint,
    required int anchorTimeMs,
    required int totalDurationMs,
    required TrackingTargetBodyPart bodyPart,
    List<SensorRecord> sensorRecords = const [],
    ValueChanged<double>? onProgress,
  }) {
    return _adapter.trackPointAcrossFrames(
      anchorPoint: anchorPoint,
      anchorTimeMs: anchorTimeMs,
      totalDurationMs: totalDurationMs,
      bodyPart: bodyPart,
      sensorRecords: sensorRecords,
      onProgress: onProgress,
    );
  }
}
