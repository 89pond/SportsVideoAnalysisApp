import 'package:flutter/material.dart';
import 'view_mode.dart';

/// 1つの描画オブジェクト（アノテーション）
class DrawingObject {
  final String id;
  final DrawingToolType type;
  final List<Offset> points;
  final Color color;
  final double strokeWidth;
  final double? calculatedAngle;          // ゴニオメーター時の計算角度 (0°〜180°)
  final String? text;                     // 指導テキストコメント
  final double fontSize;                  // テキストサイズ
  final String? targetLabel;              // AI追尾対象部位名 (例: 足首, 膝, 腰)
  final Map<int, Offset>? trajectoryMs;   // AI追尾の時系列軌跡 (経過ms -> 座標)

  DrawingObject({
    String? id,
    required this.type,
    required this.points,
    this.color = Colors.yellow,
    this.strokeWidth = 3.0,
    this.calculatedAngle,
    this.text,
    this.fontSize = 15.0,
    this.targetLabel,
    this.trajectoryMs,
  }) : id = id ?? DateTime.now().microsecondsSinceEpoch.toString();

  DrawingObject copyWith({
    String? id,
    DrawingToolType? type,
    List<Offset>? points,
    Color? color,
    double? strokeWidth,
    double? calculatedAngle,
    String? text,
    double? fontSize,
    String? targetLabel,
    Map<int, Offset>? trajectoryMs,
  }) {
    return DrawingObject(
      id: id ?? this.id,
      type: type ?? this.type,
      points: points ?? this.points,
      color: color ?? this.color,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      calculatedAngle: calculatedAngle ?? this.calculatedAngle,
      text: text ?? this.text,
      fontSize: fontSize ?? this.fontSize,
      targetLabel: targetLabel ?? this.targetLabel,
      trajectoryMs: trajectoryMs ?? this.trajectoryMs,
    );
  }

  /// 指定時刻(ms)における追尾座標を線形補間で取得
  Offset? getTrackedPositionAt(int timeMs) {
    final traj = trajectoryMs;
    if (traj == null || traj.isEmpty) {
      return points.isNotEmpty ? points.first : null;
    }
    if (traj.containsKey(timeMs)) return traj[timeMs];

    final keys = traj.keys.toList()..sort();
    if (timeMs <= keys.first) return traj[keys.first];
    if (timeMs >= keys.last) return traj[keys.last];

    for (int i = 0; i < keys.length - 1; i++) {
      final t1 = keys[i];
      final t2 = keys[i + 1];
      if (timeMs >= t1 && timeMs <= t2) {
        final ratio = (timeMs - t1) / (t2 - t1);
        return Offset.lerp(traj[t1], traj[t2], ratio);
      }
    }
    return points.isNotEmpty ? points.first : null;
  }
}
