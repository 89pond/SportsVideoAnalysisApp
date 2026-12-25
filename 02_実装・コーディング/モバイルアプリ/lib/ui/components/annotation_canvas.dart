import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/view_mode.dart';
import '../../models/drawing_object.dart';
import '../../utils/goniometer_calculator.dart';

/// 描画・角度計測・選択編集オーバーレイキャンバス
class AnnotationCanvas extends StatefulWidget {
  final DrawingToolType activeTool;
  final bool allowDirectSelect;
  final Color strokeColor;
  final double strokeWidth;
  final List<DrawingObject> objects;
  final String? selectedObjectId;
  final ValueChanged<String?>? onObjectSelected;
  final Function(DrawingObject) onObjectAdded;
  final Function(DrawingObject)? onObjectUpdated;
  final Function(Offset)? onTextRequested;
  final Function(Offset)? onTrackRequested;
  final int currentPositionMs;
  final bool showGrid;
  final bool showPlumbLine;

  const AnnotationCanvas({
    super.key,
    required this.activeTool,
    this.allowDirectSelect = false,
    this.strokeColor = Colors.yellow,
    this.strokeWidth = 3.0,
    required this.objects,
    this.selectedObjectId,
    this.onObjectSelected,
    required this.onObjectAdded,
    this.onObjectUpdated,
    this.onTextRequested,
    this.onTrackRequested,
    this.currentPositionMs = 0,
    this.showGrid = false,
    this.showPlumbLine = false,
  });

  @override
  State<AnnotationCanvas> createState() => _AnnotationCanvasState();
}

enum _DragMode { none, draw, move, resizeBR }

class _AnnotationCanvasState extends State<AnnotationCanvas> {
  List<Offset> _currentPoints = [];
  _DragMode _dragMode = _DragMode.none;
  Offset? _dragStartPt;
  Offset? _lastDragPt;
  DrawingObject? _editingObj;

  // --- 幾何計算ヘルパー（点と線分の最短距離） ---
  double _distToSegment(Offset p, Offset v, Offset w) {
    final l2 = (v.dx - w.dx) * (v.dx - w.dx) + (v.dy - w.dy) * (v.dy - w.dy);
    if (l2 == 0) return (p - v).distance;
    final t = (((p.dx - v.dx) * (w.dx - v.dx) + (p.dy - v.dy) * (w.dy - v.dy)) / l2)
        .clamp(0.0, 1.0);
    final proj = Offset(v.dx + t * (w.dx - v.dx), v.dy + t * (w.dy - v.dy));
    return (p - proj).distance;
  }

  Rect _getBoundingRect(DrawingObject obj) {
    if (obj.type == DrawingToolType.circle && obj.points.length >= 2) {
      final p1 = obj.points[0];
      final p2 = obj.points[1];
      final rx = max(10.0, (p2.dx - p1.dx).abs());
      final ry = max(10.0, (p2.dy - p1.dy).abs());
      return Rect.fromCenter(center: p1, width: rx * 2 + 16, height: ry * 2 + 16);
    } else if (obj.type == DrawingToolType.text && obj.points.isNotEmpty) {
      final p = obj.points[0];
      final tp = TextPainter(
        text: TextSpan(
          text: obj.text ?? '',
          style: TextStyle(fontSize: obj.fontSize, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      return Rect.fromLTWH(p.dx - 8, p.dy - 22, tp.width + 24, tp.height + 16);
    } else if (obj.type == DrawingToolType.aiTracker) {
      final pos = obj.getTrackedPositionAt(widget.currentPositionMs) ??
          (obj.points.isNotEmpty ? obj.points.first : Offset.zero);
      return Rect.fromCenter(center: pos, width: 44, height: 44);
    }

    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;
    for (final p in obj.points) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    return Rect.fromLTRB(minX - 12, minY - 12, maxX + 12, maxY + 12);
  }

  DrawingObject? _findHitObject(Offset pt) {
    for (int i = widget.objects.length - 1; i >= 0; i--) {
      final obj = widget.objects[i];
      if (obj.type == DrawingToolType.circle && obj.points.length >= 2) {
        final p1 = obj.points[0];
        final p2 = obj.points[1];
        final rx = max(10.0, (p2.dx - p1.dx).abs()) + 15.0;
        final ry = max(10.0, (p2.dy - p1.dy).abs()) + 15.0;
        final dx = (pt.dx - p1.dx) / rx;
        final dy = (pt.dy - p1.dy) / ry;
        if (dx * dx + dy * dy <= 1.0) return obj;
      } else if ((obj.type == DrawingToolType.arrow || obj.type == DrawingToolType.line) &&
          obj.points.length >= 2) {
        if (_distToSegment(pt, obj.points[0], obj.points[1]) < 18.0) return obj;
      } else if (obj.type == DrawingToolType.freehand && obj.points.isNotEmpty) {
        if (obj.points.length == 1) {
          if ((pt - obj.points[0]).distance < 25.0) return obj;
        } else {
          for (int k = 0; k < obj.points.length - 1; k++) {
            if (_distToSegment(pt, obj.points[k], obj.points[k + 1]) < 16.0) return obj;
          }
        }
      } else if (obj.type == DrawingToolType.angleGoniometer && obj.points.length == 3) {
        if (_distToSegment(pt, obj.points[0], obj.points[1]) < 18.0 ||
            _distToSegment(pt, obj.points[1], obj.points[2]) < 18.0) {
          return obj;
        }
        for (final p in obj.points) {
          if ((pt - p).distance < 22.0) return obj;
        }
      } else if (obj.type == DrawingToolType.text && obj.points.isNotEmpty) {
        if (_getBoundingRect(obj).contains(pt)) return obj;
      } else if (obj.type == DrawingToolType.aiTracker) {
        if (_getBoundingRect(obj).contains(pt)) return obj;
      }
    }
    return null;
  }

  void _onPanStart(DragStartDetails details) {
    final pt = details.localPosition;
    _dragStartPt = pt;
    _lastDragPt = pt;

    // 選択モード、または「直接タップ選択モードON」時に既存オブジェクト/ハンドルにヒットした場合
    final bool canSelectExisting =
        widget.activeTool == DrawingToolType.select || widget.allowDirectSelect;

    if (canSelectExisting) {
      // 選択中のオブジェクトの右下ハンドルを掴んだかチェック (リサイズ)
      if (widget.selectedObjectId != null) {
        final selected = widget.objects.cast<DrawingObject?>().firstWhere(
              (o) => o?.id == widget.selectedObjectId,
              orElse: () => null,
            );
        if (selected != null) {
          final rect = _getBoundingRect(selected);
          if ((pt - rect.bottomRight).distance < 22.0) {
            setState(() {
              _dragMode = _DragMode.resizeBR;
              _editingObj = selected;
            });
            return;
          }
        }
      }

      // 図形本体のヒット判定 (移動)
      final hit = _findHitObject(pt);
      if (hit != null) {
        widget.onObjectSelected?.call(hit.id);
        setState(() {
          _dragMode = _DragMode.move;
          _editingObj = hit;
        });
        return;
      } else if (widget.activeTool == DrawingToolType.select) {
        widget.onObjectSelected?.call(null);
        setState(() {
          _dragMode = _DragMode.none;
          _editingObj = null;
        });
        return;
      }
    }

    if (widget.activeTool == DrawingToolType.none ||
        widget.activeTool == DrawingToolType.select ||
        widget.activeTool == DrawingToolType.angleGoniometer ||
        widget.activeTool == DrawingToolType.text ||
        widget.activeTool == DrawingToolType.aiTracker) {
      return;
    }

    setState(() {
      _dragMode = _DragMode.draw;
      _currentPoints = [pt];
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final pt = details.localPosition;

    if (_dragMode == _DragMode.move && _editingObj != null && _lastDragPt != null) {
      final delta = pt - _lastDragPt!;
      final movedPoints = _editingObj!.points.map((p) => p + delta).toList();
      final updated = _editingObj!.copyWith(points: movedPoints);
      _editingObj = updated;
      _lastDragPt = pt;
      widget.onObjectUpdated?.call(updated);
      return;
    }

    if (_dragMode == _DragMode.resizeBR && _editingObj != null && _lastDragPt != null) {
      final delta = pt - _lastDragPt!;
      _lastDragPt = pt;
      DrawingObject updated = _editingObj!;
      if (updated.type == DrawingToolType.text) {
        final newSize = (updated.fontSize + delta.dy * 0.25).clamp(10.0, 42.0);
        updated = updated.copyWith(fontSize: newSize);
      } else if (updated.type == DrawingToolType.circle && updated.points.length >= 2) {
        updated = updated.copyWith(points: [updated.points[0], updated.points[1] + delta]);
      } else if (updated.points.isNotEmpty) {
        final anchor = updated.points.first;
        final scaled = updated.points.map((p) {
          final dx = p.dx - anchor.dx;
          final dy = p.dy - anchor.dy;
          return Offset(anchor.dx + dx + delta.dx * 0.5, anchor.dy + dy + delta.dy * 0.5);
        }).toList();
        updated = updated.copyWith(points: scaled);
      }
      _editingObj = updated;
      widget.onObjectUpdated?.call(updated);
      return;
    }

    if (_dragMode != _DragMode.draw) return;

    setState(() {
      if (widget.activeTool == DrawingToolType.freehand) {
        _currentPoints.add(pt);
      } else if (widget.activeTool == DrawingToolType.line ||
          widget.activeTool == DrawingToolType.arrow ||
          widget.activeTool == DrawingToolType.circle) {
        if (_currentPoints.length > 1) {
          _currentPoints[1] = pt;
        } else {
          _currentPoints.add(pt);
        }
      }
    });
  }

  void _onPanEnd(DragEndDetails details) {
    if (_dragMode == _DragMode.move || _dragMode == _DragMode.resizeBR) {
      setState(() {
        _dragMode = _DragMode.none;
        _editingObj = null;
      });
      return;
    }

    if (_dragMode != _DragMode.draw || _currentPoints.isEmpty) {
      _dragMode = _DragMode.none;
      return;
    }

    final start = _dragStartPt ?? _currentPoints.first;
    final List<Offset> finalPoints = List.from(_currentPoints);

    // タップに近い短いドラッグ時のフォールバック配置
    if (widget.activeTool == DrawingToolType.circle &&
        (finalPoints.length < 2 || (finalPoints.last - start).distance < 12.0)) {
      finalPoints
        ..clear()
        ..add(start)
        ..add(start + const Offset(35, 35));
    } else if ((widget.activeTool == DrawingToolType.arrow ||
            widget.activeTool == DrawingToolType.line) &&
        (finalPoints.length < 2 || (finalPoints.last - start).distance < 12.0)) {
      finalPoints
        ..clear()
        ..add(start)
        ..add(start + const Offset(55, -45));
    } else if (widget.activeTool == DrawingToolType.freehand && finalPoints.length == 1) {
      finalPoints.add(start + const Offset(2, 2));
    }

    final newObj = DrawingObject(
      type: widget.activeTool,
      points: finalPoints,
      color: widget.strokeColor,
      strokeWidth: widget.strokeWidth,
    );
    widget.onObjectAdded(newObj);
    widget.onObjectSelected?.call(newObj.id);

    setState(() {
      _currentPoints = [];
      _dragMode = _DragMode.none;
    });
  }

  void _onTapDown(TapDownDetails details) {
    final pt = details.localPosition;

    if (widget.activeTool == DrawingToolType.select || widget.allowDirectSelect) {
      final hit = _findHitObject(pt);
      if (hit != null) {
        widget.onObjectSelected?.call(hit.id);
        return;
      } else if (widget.activeTool == DrawingToolType.select) {
        widget.onObjectSelected?.call(null);
        return;
      }
    }

    if (widget.activeTool == DrawingToolType.none) {
      widget.onObjectSelected?.call(null);
      return;
    }

    if (widget.activeTool == DrawingToolType.text) {
      widget.onTextRequested?.call(pt);
      return;
    }

    if (widget.activeTool == DrawingToolType.aiTracker) {
      widget.onTrackRequested?.call(pt);
      return;
    }

    if (widget.activeTool == DrawingToolType.circle) {
      final newObj = DrawingObject(
        type: DrawingToolType.circle,
        points: [pt, pt + const Offset(35, 35)],
        color: widget.strokeColor,
        strokeWidth: widget.strokeWidth,
      );
      widget.onObjectAdded(newObj);
      widget.onObjectSelected?.call(newObj.id);
      return;
    }

    if (widget.activeTool == DrawingToolType.arrow ||
        widget.activeTool == DrawingToolType.line) {
      final newObj = DrawingObject(
        type: widget.activeTool,
        points: [pt, pt + const Offset(55, -45)],
        color: widget.strokeColor,
        strokeWidth: widget.strokeWidth,
      );
      widget.onObjectAdded(newObj);
      widget.onObjectSelected?.call(newObj.id);
      return;
    }

    if (widget.activeTool == DrawingToolType.angleGoniometer) {
      setState(() {
        _currentPoints.add(pt);
        if (_currentPoints.length == 3) {
          final angle = GoniometerCalculator.calculateAngle(
            _currentPoints[0],
            _currentPoints[1],
            _currentPoints[2],
          );
          final newObj = DrawingObject(
            type: DrawingToolType.angleGoniometer,
            points: List.from(_currentPoints),
            color: widget.strokeColor,
            strokeWidth: widget.strokeWidth,
            calculatedAngle: angle,
          );
          widget.onObjectAdded(newObj);
          widget.onObjectSelected?.call(newObj.id);
          _currentPoints = [];
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool shouldHandleDirect =
        widget.activeTool != DrawingToolType.none || widget.allowDirectSelect;
    return GestureDetector(
      behavior: shouldHandleDirect
          ? HitTestBehavior.opaque
          : HitTestBehavior.deferToChild,
      onPanStart: _onPanStart,
      onPanUpdate: _onPanUpdate,
      onPanEnd: _onPanEnd,
      onTapDown: _onTapDown,
      child: CustomPaint(
        size: Size.infinite,
        painter: _AnnotationPainter(
          objects: widget.objects,
          selectedObjectId: (widget.activeTool == DrawingToolType.select ||
                  widget.allowDirectSelect)
              ? widget.selectedObjectId
              : null,
          currentTool: widget.activeTool,
          currentPoints: _currentPoints,
          currentColor: widget.strokeColor,
          currentWidth: widget.strokeWidth,
          currentPositionMs: widget.currentPositionMs,
          showGrid: widget.showGrid,
          showPlumbLine: widget.showPlumbLine,
          getBoundingRect: _getBoundingRect,
        ),
      ),
    );
  }
}

class _AnnotationPainter extends CustomPainter {
  final List<DrawingObject> objects;
  final String? selectedObjectId;
  final DrawingToolType currentTool;
  final List<Offset> currentPoints;
  final Color currentColor;
  final double currentWidth;
  final int currentPositionMs;
  final bool showGrid;
  final bool showPlumbLine;
  final Rect Function(DrawingObject) getBoundingRect;

  _AnnotationPainter({
    required this.objects,
    required this.selectedObjectId,
    required this.currentTool,
    required this.currentPoints,
    required this.currentColor,
    required this.currentWidth,
    required this.currentPositionMs,
    required this.showGrid,
    required this.showPlumbLine,
    required this.getBoundingRect,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. 方眼グリッド描画
    if (showGrid) {
      final gridPaint = Paint()
        ..color = Colors.cyan.withOpacity(0.18)
        ..strokeWidth = 0.8;
      const step = 40.0;
      for (double x = 0; x < size.width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      }
      for (double y = 0; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      }
    }

    // 2. 鉛直プラムライン & 水平基準線描画
    if (showPlumbLine) {
      final plumbPaint = Paint()
        ..color = Colors.redAccent.withOpacity(0.65)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;

      final midX = size.width / 2;
      final midY = size.height / 2;
      canvas.drawLine(Offset(midX, 0), Offset(midX, size.height), plumbPaint);
      canvas.drawLine(Offset(0, midY), Offset(size.width, midY), plumbPaint);
    }

    // 3. 確定済みアノテーションの描画
    for (final obj in objects) {
      _drawObject(canvas, obj);
      if (selectedObjectId != null && obj.id == selectedObjectId) {
        _drawSelectionBox(canvas, obj);
      }
    }

    // 4. 現在ドラッグ描画中のオブジェクト描画
    if (currentPoints.isNotEmpty) {
      _drawObject(
        canvas,
        DrawingObject(
          type: currentTool,
          points: currentPoints,
          color: currentColor,
          strokeWidth: currentWidth,
        ),
      );
    }
  }

  void _drawObject(Canvas canvas, DrawingObject obj) {
    final points = obj.points;
    if (points.isEmpty) return;

    final paint = Paint()
      ..color = obj.color
      ..strokeWidth = obj.strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    switch (obj.type) {
      case DrawingToolType.freehand:
        for (int i = 0; i < points.length - 1; i++) {
          canvas.drawLine(points[i], points[i + 1], paint);
        }
        break;

      case DrawingToolType.line:
        if (points.length >= 2) {
          canvas.drawLine(points[0], points[1], paint);
        }
        break;

      case DrawingToolType.arrow:
        if (points.length >= 2) {
          _drawArrow(canvas, points[0], points[1], paint);
        }
        break;

      case DrawingToolType.circle:
        if (points.length >= 2) {
          final p1 = points[0];
          final p2 = points[1];
          final rx = max(10.0, (p2.dx - p1.dx).abs());
          final ry = max(10.0, (p2.dy - p1.dy).abs());
          final rect = Rect.fromCenter(center: p1, width: rx * 2, height: ry * 2);
          canvas.drawOval(rect, paint);
        }
        break;

      case DrawingToolType.angleGoniometer:
        _drawGoniometer(canvas, points, obj.color, obj.strokeWidth, obj.calculatedAngle);
        break;

      case DrawingToolType.text:
        _drawTextPlate(canvas, points.first, obj.text ?? '', obj.color, obj.fontSize);
        break;

      case DrawingToolType.aiTracker:
        _drawAiTracker(canvas, obj);
        break;

      default:
        break;
    }
  }

  void _drawArrow(Canvas canvas, Offset start, Offset end, Paint paint) {
    canvas.drawLine(start, end, paint);
    const arrowLength = 16.0;
    const arrowAngle = 25.0 * (pi / 180.0);
    final angle = atan2(end.dy - start.dy, end.dx - start.dx);

    final p1 = Offset(
      end.dx - arrowLength * cos(angle - arrowAngle),
      end.dy - arrowLength * sin(angle - arrowAngle),
    );
    final p2 = Offset(
      end.dx - arrowLength * cos(angle + arrowAngle),
      end.dy - arrowLength * sin(angle + arrowAngle),
    );
    canvas.drawLine(end, p1, paint);
    canvas.drawLine(end, p2, paint);
  }

  void _drawGoniometer(Canvas canvas, List<Offset> points, Color color,
      double width, double? angle) {
    final dotPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (int i = 0; i < points.length; i++) {
      canvas.drawCircle(points[i], 6.0, dotPaint);
      if (i > 0) {
        canvas.drawLine(points[i - 1], points[i], Paint()..color = color..strokeWidth = width);
      }
    }

    if (points.length == 3 && angle != null) {
      final textSpan = TextSpan(
        text: ' ${angle.toStringAsFixed(1)}° ',
        style: const TextStyle(
          color: Colors.black,
          fontSize: 13,
          fontWeight: FontWeight.bold,
          backgroundColor: Colors.yellow,
        ),
      );
      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(canvas, points[1] + const Offset(10, -25));
    }
  }

  void _drawTextPlate(Canvas canvas, Offset pos, String text, Color color, double fontSize) {
    if (text.isEmpty) return;
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.bold),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final bgRect = Rect.fromLTWH(pos.dx - 4, pos.dy - 18, textPainter.width + 16, textPainter.height + 8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bgRect, const Radius.circular(4)),
      Paint()..color = Colors.black.withOpacity(0.82),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bgRect, const Radius.circular(4)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    textPainter.paint(canvas, Offset(pos.dx + 4, pos.dy - 14));
  }

  void _drawAiTracker(Canvas canvas, DrawingObject obj) {
    final curPos = obj.getTrackedPositionAt(currentPositionMs) ??
        (obj.points.isNotEmpty ? obj.points.first : Offset.zero);

    // 1. 過去軌跡トレイルの描画 (現在時刻までの直近1.5秒分)
    final traj = obj.trajectoryMs;
    if (traj != null && traj.isNotEmpty) {
      final trailKeys = traj.keys
          .where((t) => t <= currentPositionMs && t >= currentPositionMs - 1500)
          .toList()
        ..sort();
      if (trailKeys.length >= 2) {
        final path = Path();
        for (int i = 0; i < trailKeys.length; i++) {
          final p = traj[trailKeys[i]]!;
          if (i == 0) {
            path.moveTo(p.dx, p.dy);
          } else {
            path.lineTo(p.dx, p.dy);
          }
        }
        path.lineTo(curPos.dx, curPos.dy);
        canvas.drawPath(
          path,
          Paint()
            ..color = obj.color.withOpacity(0.7)
            ..strokeWidth = 2.4
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }

    // 2. ターゲットレティクル (二重サークル + 十字線)
    final ringPaint = Paint()
      ..color = obj.color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(curPos, 14, ringPaint);
    canvas.drawCircle(curPos, 4, Paint()..color = obj.color);
    canvas.drawLine(curPos - const Offset(19, 0), curPos - const Offset(9, 0), ringPaint);
    canvas.drawLine(curPos + const Offset(9, 0), curPos + const Offset(19, 0), ringPaint);
    canvas.drawLine(curPos - const Offset(0, 19), curPos - const Offset(0, 9), ringPaint);
    canvas.drawLine(curPos + const Offset(0, 9), curPos + const Offset(0, 19), ringPaint);

    // 3. 部位ラベルバッジ
    final label = obj.targetLabel ?? 'AI追尾';
    final tp = TextPainter(
      text: TextSpan(
        text: ' 🎯 $label ',
        style: const TextStyle(
          color: Colors.black,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final bg = Rect.fromLTWH(curPos.dx + 16, curPos.dy - 24, tp.width + 4, tp.height + 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bg, const Radius.circular(4)),
      Paint()..color = obj.color,
    );
    tp.paint(canvas, Offset(bg.left + 2, bg.top + 2));
  }

  void _drawSelectionBox(Canvas canvas, DrawingObject obj) {
    final rect = getBoundingRect(obj);

    // 1. 半透明ハイライト
    canvas.drawRect(
      rect,
      Paint()..color = const Color(0xFF00E5FF).withOpacity(0.12),
    );

    // 2. 選択枠ボーダー
    canvas.drawRect(
      rect,
      Paint()
        ..color = const Color(0xFF00E5FF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // 3. 四隅ハンドル（右下はリサイズ用として少し大きく強調）
    final corners = [rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight];
    for (int i = 0; i < corners.length; i++) {
      final size = i == 3 ? 10.0 : 7.0;
      final handleRect = Rect.fromCenter(center: corners[i], width: size, height: size);
      canvas.drawRect(
        handleRect,
        Paint()..color = i == 3 ? Colors.amberAccent : const Color(0xFF00E5FF),
      );
      canvas.drawRect(
        handleRect,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AnnotationPainter oldDelegate) => true;
}
