import 'dart:math' as math;
import 'package:flutter/material.dart';

/// iCLOO風の超軽量ジョグダイヤル（回転ホイール）コントローラー
/// クルクル回すことで1フレーム単位のコマ送り・コマ戻し（逆再生感覚）を行う
class JogWheelController extends StatefulWidget {
  final ValueChanged<int> onStepMs;
  final double size;
  final Color accentColor;

  const JogWheelController({
    super.key,
    required this.onStepMs,
    this.size = 92.0,
    this.accentColor = const Color(0xFF00E5FF),
  });

  @override
  State<JogWheelController> createState() => _JogWheelControllerState();
}

class _JogWheelControllerState extends State<JogWheelController> {
  double _wheelAngle = 0.0;
  double? _lastPointerAngle;
  double _accumulatedRad = 0.0;

  // 約15度回転ごとに1コマ (33ms) 移動
  static const double _radPerFrame = 0.26;
  static const int _frameMs = 33;

  double _angleFromCenter(Offset localPos) {
    final center = Offset(widget.size / 2, widget.size / 2);
    return math.atan2(localPos.dy - center.dy, localPos.dx - center.dx);
  }

  void _onPanStart(DragStartDetails details) {
    _lastPointerAngle = _angleFromCenter(details.localPosition);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_lastPointerAngle == null) return;
    final curAngle = _angleFromCenter(details.localPosition);
    double delta = curAngle - _lastPointerAngle!;

    // -pi 〜 +pi の境界跨ぎ補正
    if (delta > math.pi) delta -= 2 * math.pi;
    if (delta < -math.pi) delta += 2 * math.pi;

    _lastPointerAngle = curAngle;
    _accumulatedRad += delta;

    setState(() {
      _wheelAngle += delta;
    });

    while (_accumulatedRad >= _radPerFrame) {
      _accumulatedRad -= _radPerFrame;
      widget.onStepMs(_frameMs);
    }
    while (_accumulatedRad <= -_radPerFrame) {
      _accumulatedRad += _radPerFrame;
      widget.onStepMs(-_frameMs);
    }
  }

  void _onPanEnd(DragEndDetails details) {
    _lastPointerAngle = null;
    _accumulatedRad = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanStart: _onPanStart,
      onPanUpdate: _onPanUpdate,
      onPanEnd: _onPanEnd,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _JogWheelPainter(
            angle: _wheelAngle,
            accentColor: widget.accentColor,
          ),
        ),
      ),
    );
  }
}

class _JogWheelPainter extends CustomPainter {
  final double angle;
  final Color accentColor;

  _JogWheelPainter({required this.angle, required this.accentColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 2;

    // 外枠 (軽量単色半透明 - BackdropFilter不使用)
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = const Color(0xCC0D1117),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = accentColor.withOpacity(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // 回転ノッチ目盛り
    final notchPaint = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 12; i++) {
      final a = angle + (i * math.pi / 6);
      final p1 = Offset(center.dx + (radius - 9) * math.cos(a), center.dy + (radius - 9) * math.sin(a));
      final p2 = Offset(center.dx + (radius - 3) * math.cos(a), center.dy + (radius - 3) * math.sin(a));
      canvas.drawLine(p1, p2, notchPaint);
    }

    // 指を掛けるくぼみドット (回転に合わせて移動)
    final knobPos = Offset(
      center.dx + (radius * 0.56) * math.cos(angle - math.pi / 2),
      center.dy + (radius * 0.56) * math.sin(angle - math.pi / 2),
    );
    canvas.drawCircle(
      knobPos,
      8.5,
      Paint()..color = accentColor.withOpacity(0.85),
    );

    // 中央ラベル
    final tp = TextPainter(
      text: const TextSpan(
        text: 'JOG',
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.white70),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _JogWheelPainter oldDelegate) => oldDelegate.angle != angle;
}
