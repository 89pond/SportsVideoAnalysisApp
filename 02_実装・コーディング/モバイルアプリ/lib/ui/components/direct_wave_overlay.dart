import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/sensor_record.dart';
import '../../models/waveform_series.dart';

/// 動画映像の上に直接透過オーバーレイするセンサー波形ウィジェット
class DirectWaveOverlay extends StatelessWidget {
  final List<SensorRecord> records;
  final Duration currentPosition;
  final Set<WaveformSeries> selectedSeries;
  final Map<WaveformSeries, Color> seriesColors;
  final Color accentColor;
  final String currentValueText;

  const DirectWaveOverlay({
    super.key,
    required this.records,
    required this.currentPosition,
    required this.selectedSeries,
    this.seriesColors = const {},
    required this.accentColor,
    required this.currentValueText,
  });

  Color _colorFor(WaveformSeries s) => seriesColors[s] ?? s.color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        height: 112,
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Color(0xB3000000),
              Color(0x20000000),
              Colors.transparent,
            ],
            stops: [0.0, 0.75, 1.0],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            // 上部タグ行: 凡例 + 現在値バッジ
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 5,
                    runSpacing: 2,
                    children: selectedSeries.map((s) {
                      final c = _colorFor(s);
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              s.label,
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.65),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: accentColor, width: 1),
                  ),
                  child: Text(
                    currentValueText,
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      color: accentColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            // 波形描画キャンバス
            SizedBox(
              height: 78,
              child: CustomPaint(
                painter: _DirectWavePainter(
                  records: records,
                  centerMs: currentPosition.inMilliseconds,
                  selectedSeries: selectedSeries,
                  colorFor: _colorFor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DirectWavePainter extends CustomPainter {
  final List<SensorRecord> records;
  final int centerMs;
  final Set<WaveformSeries> selectedSeries;
  final Color Function(WaveformSeries) colorFor;

  _DirectWavePainter({
    required this.records,
    required this.centerMs,
    required this.selectedSeries,
    required this.colorFor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.62;

    // ベース基準線
    final baseLinePaint = Paint()
      ..color = Colors.white.withOpacity(0.18)
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), baseLinePaint);

    if (records.isEmpty || selectedSeries.isEmpty) return;

    const int windowMs = 4000;
    final int minMs = centerMs - (windowMs ~/ 2);
    final int maxMs = centerMs + (windowMs ~/ 2);

    // ウィンドウ内のレコードを抽出
    final visible = records
        .where((r) => r.elapsedMilliseconds >= minMs && r.elapsedMilliseconds <= maxMs)
        .toList();

    if (visible.isNotEmpty) {
      for (final series in selectedSeries) {
        final c = colorFor(series);
        final isTotal = series.name.contains('Total');
        final wavePaint = Paint()
          ..color = c
          ..strokeWidth = isTotal ? 2.5 : 1.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        final path = Path();
        for (int i = 0; i < visible.length; i++) {
          final r = visible[i];
          final frac = (r.elapsedMilliseconds - minMs) / windowMs;
          final x = frac * size.width;
          final normVal = _normalizeValue(series, series.getValue(r));
          final y = (midY - normVal * (size.height * 0.48)).clamp(4.0, size.height - 4.0);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        canvas.drawPath(path, wavePaint);
      }
    }

    // 中央の現在時刻ライン (赤)
    final cx = size.width / 2;
    final cursorPaint = Paint()
      ..color = Colors.redAccent
      ..strokeWidth = 2.0;
    for (double y = 0; y < size.height; y += 6) {
      canvas.drawLine(Offset(cx, y), Offset(cx, min(y + 3, size.height)), cursorPaint);
    }
  }

  double _normalizeValue(WaveformSeries s, double raw) {
    switch (s) {
      case WaveformSeries.accelTotal:
      case WaveformSeries.accelZ:
        return (raw - 1.0) / 2.0;
      case WaveformSeries.accelX:
      case WaveformSeries.accelY:
        return raw / 2.5;
      case WaveformSeries.gyroX:
      case WaveformSeries.gyroY:
      case WaveformSeries.gyroZ:
      case WaveformSeries.gyroTotal:
        return raw / 400.0;
      case WaveformSeries.angleX:
      case WaveformSeries.angleY:
      case WaveformSeries.angleZ:
      case WaveformSeries.angleTotal:
        return raw / 60.0;
    }
  }

  @override
  bool shouldRepaint(covariant _DirectWavePainter oldDelegate) => true;
}
