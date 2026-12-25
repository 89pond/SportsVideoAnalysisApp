import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/view_mode.dart';

/// 画面右端のスリム縦型アノテーションツールバー（幅46px・折りたたみ対応・色/太さポップオーバー対応）
class SlenderAnnotationBar extends StatefulWidget {
  final DrawingToolType activeTool;
  final ValueChanged<DrawingToolType> onToolSelected;
  final bool allowDirectSelect;
  final ValueChanged<bool>? onAllowDirectSelectChanged;
  final Color selectedColor;
  final ValueChanged<Color> onColorChanged;
  final double strokeWidth;
  final ValueChanged<double> onStrokeWidthChanged;
  final bool hasSelection;
  final VoidCallback onDeleteSelected;
  final VoidCallback onUndo;

  const SlenderAnnotationBar({
    super.key,
    required this.activeTool,
    required this.onToolSelected,
    this.allowDirectSelect = false,
    this.onAllowDirectSelectChanged,
    required this.selectedColor,
    required this.onColorChanged,
    required this.strokeWidth,
    required this.onStrokeWidthChanged,
    required this.hasSelection,
    required this.onDeleteSelected,
    required this.onUndo,
  });

  @override
  State<SlenderAnnotationBar> createState() => _SlenderAnnotationBarState();
}

class _SlenderAnnotationBarState extends State<SlenderAnnotationBar> {
  bool _isCollapsed = false;
  bool _showStylePopover = false;

  static const List<Color> _palette = [
    Color(0xFFFFD600), // Yellow
    Color(0xFFFF5252), // Red
    Color(0xFF00E5FF), // Cyan
    Color(0xFF69F0AE), // Green
    Color(0xFFFF9100), // Orange
    Color(0xFFE040FB), // Purple
    Colors.white,
  ];

  @override
  Widget build(BuildContext context) {
    if (_isCollapsed) {
      return Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.only(top: 44),
          child: GestureDetector(
            onTap: () => setState(() => _isCollapsed = false),
            child: Container(
              width: 24,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF00E5FF).withOpacity(0.32),
                border: Border.all(color: const Color(0xFF00E5FF).withOpacity(0.7)),
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
              ),
              child: const Icon(Icons.chevron_left, color: Color(0xFF00E5FF), size: 18),
            ),
          ),
        ),
      );
    }

    // Row で並べることで、左側に展開するスタイルパレットのタップ判定(HitTest)を100%有効にする
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. カラー・太さポップオーバー (ツールバー左側に展開)
        if (_showStylePopover)
          Padding(
            padding: const EdgeInsets.only(top: 76, right: 8),
            child: _buildStylePopover(),
          ),

        // 2. スリム縦型バー本体
        Container(
          width: 46,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height - 72,
          ),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF0F141C).withOpacity(0.92),
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: Colors.white24),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.65), blurRadius: 16),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 最小化トグル
                _iconButton(
                  icon: Icons.chevron_right,
                  tooltip: 'ツールバーを隠す',
                  onTap: () => setState(() {
                    _isCollapsed = true;
                    _showStylePopover = false;
                  }),
                ),

                // ゴミ箱（選択中は赤く強調）
                _iconButton(
                  icon: Icons.delete_outline,
                  tooltip: widget.hasSelection ? '選択中の図形・文字を削除 (Delキー可)' : '直前の図形を削除',
                  isDangerHighlighted: widget.hasSelection,
                  onTap: widget.onDeleteSelected,
                ),

                // Undo
                _iconButton(
                  icon: Icons.undo,
                  tooltip: '直前の描画を元に戻す',
                  onTap: widget.onUndo,
                ),

                // カラー・太さボタン（現在色＋太さインジケータ）
                GestureDetector(
                  onTap: () => setState(() => _showStylePopover = !_showStylePopover),
                  child: Tooltip(
                    message: '色・線の太さを変更',
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _showStylePopover ? Colors.white12 : Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: widget.selectedColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                  ),
                ),

                // 直接タップ選択モード切替 (ON: どのモードでも図形タップで選択 / OFF: 👆選択ボタン必須)
                Tooltip(
                  message: widget.allowDirectSelect
                      ? '直接タップ選択: ON (タップですぐ選択可能)'
                      : '直接タップ選択: OFF (👆選択ボタン押下時のみ選択)',
                  child: GestureDetector(
                    onTap: () => widget.onAllowDirectSelectChanged?.call(!widget.allowDirectSelect),
                    child: Container(
                      width: 34,
                      height: 34,
                      margin: const EdgeInsets.symmetric(vertical: 1),
                      decoration: BoxDecoration(
                        color: widget.allowDirectSelect
                            ? Colors.amberAccent.withOpacity(0.25)
                            : Colors.transparent,
                        shape: BoxShape.circle,
                        border: widget.allowDirectSelect
                            ? Border.all(color: Colors.amberAccent, width: 1.2)
                            : null,
                      ),
                      child: Icon(
                        Icons.ads_click,
                        size: 16,
                        color: widget.allowDirectSelect ? Colors.amberAccent : Colors.white54,
                      ),
                    ),
                  ),
                ),

                const Divider(color: Colors.white12, indent: 8, endIndent: 8, height: 8),

                // ツール群
                _toolButton(DrawingToolType.none, Icons.pan_tool_outlined, '動画操作・ピンチズーム'),
                _toolButton(DrawingToolType.select, Icons.touch_app, '図形・文字の選択・移動・リサイズ'),
                _toolButton(DrawingToolType.circle, Icons.circle_outlined, '円・サークル'),
                _lineToolButton(), // ただの直線
                _toolButton(DrawingToolType.arrow, Icons.north_east, '矢印ライン'),
                _toolButton(DrawingToolType.freehand, Icons.edit, 'フリーハンド'),
                _toolButton(DrawingToolType.angleGoniometer, Icons.architecture, '3点角度計測'),
                _toolButton(DrawingToolType.text, Icons.title, '文字コメント入力'),
                _toolButton(DrawingToolType.aiTracker, Icons.gps_fixed, 'AI自動追尾ロックオン'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStylePopover() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF141A26).withOpacity(0.96),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.75), blurRadius: 14),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('色を選択:', style: TextStyle(fontSize: 10, color: Colors.white70)),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: () => setState(() => _showStylePopover = false),
                child: const Icon(Icons.close, size: 14, color: Colors.white54),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: _palette.map((c) {
              final active = widget.selectedColor.value == c.value;
              return GestureDetector(
                onTap: () => widget.onColorChanged(c),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: active ? Colors.white : Colors.white24,
                      width: active ? 2.5 : 1.0,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          const Text('線の太さ:', style: TextStyle(fontSize: 10, color: Colors.white70)),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _widthChip('細', 2.0),
              _widthChip('中', 3.5),
              _widthChip('太', 6.0),
              _widthChip('極太', 9.0),
            ],
          ),
        ],
      ),
    );
  }

  Widget _widthChip(String label, double width) {
    final active = (widget.strokeWidth - width).abs() < 0.6;
    return GestureDetector(
      onTap: () => widget.onStrokeWidthChanged(width),
      child: Container(
        margin: const EdgeInsets.only(right: 5),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF00E5FF) : Colors.white10,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? const Color(0xFF00E5FF) : Colors.white24),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: active ? Colors.black : Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _lineToolButton() {
    final isActive = widget.activeTool == DrawingToolType.line;
    return Tooltip(
      message: '直線ライン',
      child: GestureDetector(
        onTap: () {
          setState(() => _showStylePopover = false);
          widget.onToolSelected(DrawingToolType.line);
        },
        child: Container(
          width: 34,
          height: 34,
          margin: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFF00E5FF) : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Transform.rotate(
            angle: -math.pi / 4,
            child: Icon(
              Icons.horizontal_rule,
              size: 18,
              color: isActive ? Colors.black : Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolButton(DrawingToolType tool, IconData icon, String tooltip) {
    final isActive = widget.activeTool == tool;
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: () {
          setState(() => _showStylePopover = false);
          widget.onToolSelected(tool);
        },
        child: Container(
          width: 34,
          height: 34,
          margin: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFF00E5FF) : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: 17,
            color: isActive ? Colors.black : Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _iconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool isDangerHighlighted = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          margin: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            color: isDangerHighlighted ? Colors.redAccent : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: 17,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
