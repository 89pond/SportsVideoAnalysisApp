import 'package:flutter/material.dart';
import '../../models/view_mode.dart';

/// 画面右端のスリム縦型アノテーションツールバー（幅46px・折りたたみ対応）
class SlenderAnnotationBar extends StatefulWidget {
  final DrawingToolType activeTool;
  final ValueChanged<DrawingToolType> onToolSelected;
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

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 1. スリム縦型バー本体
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
                  tooltip: widget.hasSelection ? '選択中の図形・文字を削除' : '直前の図形を削除',
                  isDangerHighlighted: widget.hasSelection,
                  onTap: widget.onDeleteSelected,
                ),

                // Undo
                _iconButton(
                  icon: Icons.undo,
                  tooltip: '直前の描画を元に戻す',
                  onTap: widget.onUndo,
                ),

                // カラー・太さボタン
                GestureDetector(
                  onTap: () => setState(() => _showStylePopover = !_showStylePopover),
                  child: Tooltip(
                    message: '色・線の太さを変更',
                    child: Container(
                      width: 33,
                      height: 33,
                      alignment: Alignment.center,
                      child: Container(
                        width: 17,
                        height: 17,
                        decoration: BoxDecoration(
                          color: widget.selectedColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                  ),
                ),

                const Divider(color: Colors.white12, indent: 8, endIndent: 8, height: 8),

                // ツール群
                _toolButton(DrawingToolType.none, Icons.pan_tool_outlined, '動画操作・ピンチズーム'),
                _toolButton(DrawingToolType.select, Icons.touch_app, '図形・文字の選択・移動・リサイズ'),
                _toolButton(DrawingToolType.circle, Icons.circle_outlined, '円・サークル'),
                _toolButton(DrawingToolType.arrow, Icons.north_east, '矢印ライン'),
                _toolButton(DrawingToolType.freehand, Icons.edit, 'フリーハンド'),
                _toolButton(DrawingToolType.angleGoniometer, Icons.architecture, '3点角度計測'),
                _toolButton(DrawingToolType.text, Icons.title, '文字コメント入力'),
                _toolButton(DrawingToolType.aiTracker, Icons.gps_fixed, 'AI自動追尾ロックオン'),
              ],
            ),
          ),
        ),

        // 2. カラー・太さポップオーバー (ツールバー左側に展開)
        if (_showStylePopover)
          Positioned(
            top: 90,
            right: 54,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF141A26).withOpacity(0.95),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white24),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.7), blurRadius: 14),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: _palette.map((c) {
                      final active = widget.selectedColor.value == c.value;
                      return GestureDetector(
                        onTap: () {
                          widget.onColorChanged(c);
                          setState(() => _showStylePopover = false);
                        },
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: active ? Colors.white : Colors.transparent,
                              width: 2.2,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('太さ:', style: TextStyle(fontSize: 10, color: Colors.white70)),
                      const SizedBox(width: 6),
                      _widthChip('細', 2.0),
                      _widthChip('中', 3.5),
                      _widthChip('太', 6.0),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _widthChip(String label, double width) {
    final active = (widget.strokeWidth - width).abs() < 0.5;
    return GestureDetector(
      onTap: () => widget.onStrokeWidthChanged(width),
      child: Container(
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF00E5FF) : Colors.white10,
          borderRadius: BorderRadius.circular(10),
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
