import 'package:flutter/material.dart';
import 'view_mode.dart';

/// 1つの描画オブジェクト（アノテーション）
class DrawingObject {
  final String id;
  final DrawingToolType type;
  final List<Offset> points;
  final Color color;
  final double strokeWidth;
  final double? calculatedAngle; // ゴニオメーター時の計算角度 (0°〜180°)
  final String? text;            // 指導テキストコメント
  final double fontSize;         // テキストサイズ

  DrawingObject({
    String? id,
    required this.type,
    required this.points,
    this.color = Colors.yellow,
    this.strokeWidth = 3.0,
    this.calculatedAngle,
    this.text,
    this.fontSize = 15.0,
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
    );
  }
}
