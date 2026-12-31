import 'dart:async';
import 'package:flutter/material.dart';

/// タップで1コマ移動、長押しで指定間隔ごとに連続コマ送りする軽量ボタン
class StepRepeatButton extends StatefulWidget {
  final String label;
  final VoidCallback onStep;
  final int repeatIntervalMs;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final double fontSize;

  const StepRepeatButton({
    super.key,
    required this.label,
    required this.onStep,
    this.repeatIntervalMs = 120,
    this.color,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    this.fontSize = 11,
  });

  @override
  State<StepRepeatButton> createState() => _StepRepeatButtonState();
}

class _StepRepeatButtonState extends State<StepRepeatButton> {
  Timer? _initialDelayTimer;
  Timer? _repeatTimer;
  bool _isPressed = false;

  void _startPress() {
    if (_isPressed) return;
    setState(() => _isPressed = true);
    // 1. まず押した瞬間に1コマ進める
    widget.onStep();

    // 2. 300ms以上長押しされたら連続コマ送り開始
    _initialDelayTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || !_isPressed) return;
      _repeatTimer = Timer.periodic(
        Duration(milliseconds: widget.repeatIntervalMs.clamp(30, 500)),
        (_) {
          if (mounted && _isPressed) {
            widget.onStep();
          }
        },
      );
    });
  }

  void _stopPress() {
    _initialDelayTimer?.cancel();
    _initialDelayTimer = null;
    _repeatTimer?.cancel();
    _repeatTimer = null;
    if (_isPressed && mounted) {
      setState(() => _isPressed = false);
    }
  }

  @override
  void dispose() {
    _initialDelayTimer?.cancel();
    _repeatTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    return GestureDetector(
      onTapDown: (_) => _startPress(),
      onTapUp: (_) => _stopPress(),
      onTapCancel: _stopPress,
      child: Container(
        padding: widget.padding,
        decoration: BoxDecoration(
          color: _isPressed
              ? (c ?? const Color(0xFF00E5FF)).withOpacity(0.35)
              : (c != null ? c.withOpacity(0.18) : Colors.white10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _isPressed ? const Color(0xFF00E5FF) : (c ?? Colors.white24),
            width: 0.9,
          ),
        ),
        child: Text(
          widget.label,
          style: TextStyle(
            fontSize: widget.fontSize,
            fontWeight: FontWeight.bold,
            color: c ?? Colors.white,
          ),
        ),
      ),
    );
  }
}
