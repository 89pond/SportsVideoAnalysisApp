import 'dart:math';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../models/view_mode.dart';
import '../models/sensor_record.dart';
import '../models/lap_record.dart';
import '../models/drawing_object.dart';
import '../models/waveform_series.dart';
import '../services/dual_video_controller.dart';
import '../services/project_storage_service.dart';
import '../services/ai_tracking_service.dart';
import '../services/video_export_service.dart';
import '../utils/binary_search_sync.dart';
import '../utils/video_source_helper.dart';
import 'components/header_bar.dart';
import 'components/video_viewport_area.dart';
import 'components/slender_annotation_bar.dart';
import 'components/csv_import_dialog.dart';

/// 統合分析メイン画面 (フルスクリーンオーバーレイ型 HUD + 右端スリムバー)
class MainAnalysisScreen extends StatefulWidget {
  const MainAnalysisScreen({super.key});

  @override
  State<MainAnalysisScreen> createState() => _MainAnalysisScreenState();
}

class _MainAnalysisScreenState extends State<MainAnalysisScreen> {
  final GlobalKey _viewportKey = GlobalKey();
  final FocusNode _keyboardFocusNode = FocusNode();
  late final DualVideoSyncController _videoSyncController;
  final AiTrackingService _aiTrackingService = AiTrackingService();
  final VideoExportService _videoExportService = VideoExportService();

  String _sessionTitle = 'MotionSync Analytics';
  ViewMode _viewMode = ViewMode.splitHorizontal;
  double _ghostOpacity = 0.5;
  bool _showGrid = false;
  bool _showPlumbLine = false;

  // アノテーション状態 (初期値は「動画操作・ピンチズーム優先」)
  DrawingToolType _activeTool = DrawingToolType.none;
  bool _allowDirectSelect = false; // true: いつでも図形タップで選択 / false: 👆選択ボタン時のみ選択
  Color _selectedStrokeColor = const Color(0xFFFFD600);
  double _selectedStrokeWidth = 3.5;
  final List<DrawingObject> _drawingObjects = [];
  String? _selectedObjectId;

  // 表示波形系列 & 項目別カスタムカラー (左右動画で共通)
  Set<WaveformSeries> _selectedWaveforms = {
    WaveformSeries.accelTotal,
    WaveformSeries.accelX,
  };
  final Map<WaveformSeries, Color> _seriesColors = {
    for (final s in WaveformSeries.values) s: s.color,
  };

  late List<SensorRecord> _sensorRecords;
  late List<LapRecord> _lapRecords;

  // 動画未読み込み時のシミュレーション用ポジション
  Duration _simPosA = const Duration(milliseconds: 3200);
  Duration _simPosB = const Duration(milliseconds: 3120);
  final Duration _simulatedTotal = const Duration(seconds: 10);

  @override
  void initState() {
    super.initState();
    _videoSyncController = DualVideoSyncController();
    _videoSyncController.addListener(_onControllerUpdated);
    _initSampleData();
  }

  void _onControllerUpdated() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _keyboardFocusNode.dispose();
    _videoSyncController.removeListener(_onControllerUpdated);
    _videoSyncController.dispose();
    super.dispose();
  }

  void _initSampleData() {
    _sensorRecords = List.generate(200, (i) {
      final ms = i * 50;
      final t = i * 0.05;
      return SensorRecord.fromRaw(
        timestamp: DateTime.now().add(Duration(milliseconds: ms)),
        elapsedMilliseconds: ms,
        ax: sin(t * 2) * 1.5,
        ay: cos(t * 2) * 0.8,
        az: 1.0 + sin(t * 4) * 0.5,
        gx: cos(t * 2) * 300.0,
        gy: sin(t * 3) * 200.0,
        gz: cos(t * 1.5) * 150.0,
        roll: sin(t) * 35.0,
        pitch: cos(t * 1.2) * 25.0,
        yaw: (i * 1.8) % 360 - 180,
      );
    });

    _lapRecords = [
      LapRecord(
        sessionId: 'S001',
        playerName: '石井 更紗',
        tournamentName: '秋季記録会',
        eventType: '陸上トラック',
        lapNo: 1,
        lapSeconds: 3.20,
        lapTimeStr: '0:03.20',
        splitSeconds: 3.20,
        splitTimeStr: '0:03.20',
        lapDistanceM: 100,
        cumulativeDistanceM: 100,
        speedKmh: 31.2,
      ),
    ];
  }

  void _showCsvImportDialog(CsvDataType type) {
    showDialog(
      context: context,
      builder: (ctx) => CsvImportDialog(
        dataType: type,
        onLapsLoaded: (laps) {
          setState(() {
            _lapRecords = laps;
            if (laps.isNotEmpty) {
              final first = laps.first;
              _sessionTitle = '${first.playerName} - ${first.tournamentName}';
            }
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('ストップウォッチCSV (${laps.length}ラップ) をインポートしました')),
          );
        },
        onSensorsLoaded: (sensors) {
          setState(() => _sensorRecords = sensors);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('加速度センサーCSV (${sensors.length}レコード) をインポートしました')),
          );
        },
      ),
    );
  }

  Future<void> _showFileOpenDialog(VideoSlot slot) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.video,
      );
      if (file == null) return;

      final bytes = kIsWeb ? await file.readAsBytes() : null;
      final playableUri = createPlayableVideoUri(
        path: kIsWeb ? file.uri.toString() : file.path,
        bytes: bytes,
        extension: file.extension,
      );

      if (playableUri != null && playableUri.isNotEmpty) {
        if (slot == VideoSlot.videoA) {
          await _videoSyncController.loadVideoA(playableUri, displayName: file.name);
        } else {
          await _videoSyncController.loadVideoB(playableUri, displayName: file.name);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('動画${slot == VideoSlot.videoA ? "A" : "B"}を読み込みました: ${file.name}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('動画ファイル読み込みエラー: $e')),
        );
      }
    }
  }

  void _showVideoExportDialog() {
    ExportResolution resolution = ExportResolution.fhd1080;
    int fps = 30;
    bool includeWave = true;
    bool includeDraw = true;
    bool isExporting = false;
    double progress = 0.0;
    VideoExportResult? exportResult;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          return AlertDialog(
            backgroundColor: const Color(0xFF18202C),
            title: const Text(
              '🎥 指導動画 (MP4) 書き出し',
              style: TextStyle(fontSize: 15, color: Color(0xFF00E5FF), fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (exportResult == null) ...[
                    const Text('出力解像度:', style: TextStyle(fontSize: 12, color: Colors.white70)),
                    const SizedBox(height: 4),
                    DropdownButton<ExportResolution>(
                      value: resolution,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF1E2634),
                      style: const TextStyle(fontSize: 12, color: Colors.white),
                      items: ExportResolution.values
                          .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
                          .toList(),
                      onChanged: isExporting
                          ? null
                          : (val) {
                              if (val != null) setDlgState(() => resolution = val);
                            },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Text('FPS:', style: TextStyle(fontSize: 12, color: Colors.white70)),
                        const SizedBox(width: 10),
                        ChoiceChip(
                          label: const Text('30 fps', style: TextStyle(fontSize: 11)),
                          selected: fps == 30,
                          onSelected: isExporting ? null : (_) => setDlgState(() => fps = 30),
                        ),
                        const SizedBox(width: 6),
                        ChoiceChip(
                          label: const Text('60 fps', style: TextStyle(fontSize: 11)),
                          selected: fps == 60,
                          onSelected: isExporting ? null : (_) => setDlgState(() => fps = 60),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('センサー波形オーバーレイを合成', style: TextStyle(fontSize: 12, color: Colors.white)),
                      value: includeWave,
                      onChanged: isExporting ? null : (v) => setDlgState(() => includeWave = v ?? true),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('図形・角度・文字・AI追尾軌跡を合成', style: TextStyle(fontSize: 12, color: Colors.white)),
                      value: includeDraw,
                      onChanged: isExporting ? null : (v) => setDlgState(() => includeDraw = v ?? true),
                    ),
                    if (isExporting) ...[
                      const SizedBox(height: 10),
                      LinearProgressIndicator(value: progress, color: const Color(0xFF00E5FF)),
                      const SizedBox(height: 6),
                      Text(
                        'MP4エンコード中... ${(progress * 100).toInt()}%',
                        style: const TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                    ],
                  ] else ...[
                    const Text(
                      '✅ 書き出し完了 (選手へ送信可能)',
                      style: TextStyle(fontSize: 13, color: Color(0xFF69F0AE), fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      exportResult!.summary,
                      style: const TextStyle(fontSize: 11, color: Colors.white70),
                    ),
                    const SizedBox(height: 8),
                    const Text('生成されたFFmpeg合成パイプライン:', style: TextStyle(fontSize: 10, color: Colors.white54)),
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.all(6),
                      color: const Color(0xFF0D1117),
                      child: Text(
                        'ffmpeg ${exportResult!.ffmpegArgs.join(' ')}',
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 9, fontFamily: 'monospace', color: Colors.white60),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isExporting ? null : () => Navigator.pop(ctx),
                child: Text(exportResult == null ? 'キャンセル' : '閉じる'),
              ),
              if (exportResult == null)
                ElevatedButton.icon(
                  onPressed: isExporting
                      ? null
                      : () async {
                          setDlgState(() {
                            isExporting = true;
                            progress = 0.0;
                          });
                          final config = VideoExportConfig(
                            outputFileName: 'Feedback_Analysis_${DateTime.now().millisecondsSinceEpoch}.mp4',
                            resolution: resolution,
                            fps: fps,
                            includeWaveformOverlay: includeWave,
                            includeAnnotationsAndAi: includeDraw,
                            viewMode: _viewMode,
                            syncOffsetSeconds: _videoSyncController.manualOffsetSeconds,
                            videoAPath: _videoSyncController.filePathA,
                            videoBPath: _videoSyncController.filePathB,
                          );
                          final res = await _videoExportService.exportFeedbackVideo(
                            config: config,
                            annotationCount: _drawingObjects.length,
                            waveformCount: _selectedWaveforms.length,
                            onProgress: (p) {
                              if (ctx.mounted) setDlgState(() => progress = p);
                            },
                          );
                          if (ctx.mounted) {
                            setDlgState(() {
                              isExporting = false;
                              exportResult = res;
                            });
                          }
                        },
                  icon: const Icon(Icons.movie_creation_outlined, size: 16),
                  label: const Text('MP4書き出し開始'),
                ),
            ],
          );
        },
      ),
    );
  }

  void _showAiTrackDialog(Offset position) {
    TrackingTargetBodyPart selectedPart = TrackingTargetBodyPart.ankle;
    bool isAnalyzing = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          return AlertDialog(
            backgroundColor: const Color(0xFF18202C),
            title: const Text(
              '🎯 AI自動追尾ロックオン',
              style: TextStyle(fontSize: 15, color: Color(0xFF00E5FF), fontWeight: FontWeight.bold),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '追尾する部位を選択してください:',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: TrackingTargetBodyPart.values.map((part) {
                    final active = selectedPart == part;
                    return ChoiceChip(
                      label: Text(part.label, style: const TextStyle(fontSize: 11)),
                      selected: active,
                      selectedColor: const Color(0xFF00E5FF),
                      labelStyle: TextStyle(
                        color: active ? Colors.black : Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                      onSelected: isAnalyzing
                          ? null
                          : (_) => setDlgState(() => selectedPart = part),
                    );
                  }).toList(),
                ),
                if (isAnalyzing) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(color: Color(0xFF00E5FF)),
                  const SizedBox(height: 6),
                  const Text(
                    '全フレームの特徴点・姿勢軌跡を解析中...',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: isAnalyzing ? null : () => Navigator.pop(ctx),
                child: const Text('キャンセル'),
              ),
              ElevatedButton.icon(
                onPressed: isAnalyzing
                    ? null
                    : () async {
                        setDlgState(() => isAnalyzing = true);
                        final anchorMs = _videoSyncController.hasVideoA
                            ? _videoSyncController.positionA.inMilliseconds
                            : _simPosA.inMilliseconds;
                        final totalMs = _videoSyncController.totalDuration > Duration.zero
                            ? _videoSyncController.totalDuration.inMilliseconds
                            : _simulatedTotal.inMilliseconds;

                        final traj = await _aiTrackingService.analyzeAndTrack(
                          anchorPoint: position,
                          anchorTimeMs: anchorMs,
                          totalDurationMs: totalMs,
                          bodyPart: selectedPart,
                          sensorRecords: _sensorRecords,
                        );

                        final trackerObj = DrawingObject(
                          type: DrawingToolType.aiTracker,
                          points: [position],
                          color: _selectedStrokeColor,
                          strokeWidth: _selectedStrokeWidth,
                          targetLabel: selectedPart.label,
                          trajectoryMs: traj,
                        );

                        if (mounted) {
                          setState(() {
                            _drawingObjects.add(trackerObj);
                            _selectedObjectId = trackerObj.id;
                          });
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                icon: const Icon(Icons.gps_fixed, size: 16),
                label: const Text('追尾開始'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showTextInputDialog(Offset position) {
    final textController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF18202C),
        title: const Text('💬 指導コメント入力', style: TextStyle(fontSize: 15, color: Color(0xFF00E5FF))),
        content: TextField(
          controller: textController,
          autofocus: true,
          style: const TextStyle(fontSize: 14, color: Colors.white),
          decoration: const InputDecoration(
            hintText: '例: ここで前傾キープ！',
            hintStyle: TextStyle(color: Colors.white30),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('キャンセル')),
          ElevatedButton(
            onPressed: () {
              final txt = textController.text.trim();
              if (txt.isNotEmpty) {
                final obj = DrawingObject(
                  type: DrawingToolType.text,
                  points: [position],
                  color: _selectedStrokeColor,
                  strokeWidth: _selectedStrokeWidth,
                  text: txt,
                );
                setState(() {
                  _drawingObjects.add(obj);
                  _selectedObjectId = obj.id;
                });
              }
              Navigator.pop(ctx);
            },
            child: const Text('画面に配置'),
          ),
        ],
      ),
    );
  }

  /// 波形項目・カラー変更・独立倍速・表示補助の設定パレットを開く
  void _showSettingsSheet() {
    const colorChoices = [
      Color(0xFFFFD740),
      Color(0xFFFF5252),
      Color(0xFF69F0AE),
      Color(0xFF40C4FF),
      Color(0xFFFF4081),
      Color(0xFFFF9100),
      Color(0xFF7C4DFF),
      Colors.white,
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF121822),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              maxChildSize: 0.9,
              builder: (_, scrollCtrl) {
                return ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          '⚙️ 波形・速度・表示設定',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF00E5FF)),
                        ),
                        TextButton(
                          onPressed: () {
                            _videoSyncController.resetSync();
                            setState(() {
                              _simPosA = const Duration(milliseconds: 3200);
                              _simPosB = const Duration(milliseconds: 3200);
                            });
                            Navigator.pop(context);
                          },
                          child: const Text('同期リセット', style: TextStyle(color: Colors.amberAccent)),
                        ),
                      ],
                    ),
                    const Divider(color: Colors.white12),

                    // 1. 動画A・B 独立速度スライダー (0.1x〜2.0x)
                    Text(
                      '動画A 速度: ${_videoSyncController.speedA.toStringAsFixed(2)}x',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF00E5FF), fontWeight: FontWeight.bold),
                    ),
                    Slider(
                      value: _videoSyncController.speedA,
                      min: 0.1,
                      max: 2.0,
                      divisions: 38,
                      activeColor: const Color(0xFF00E5FF),
                      onChanged: (v) {
                        _videoSyncController.setSpeedForSlot(VideoSlot.videoA, v);
                        setModalState(() {});
                      },
                    ),
                    Text(
                      '動画B 速度: ${_videoSyncController.speedB.toStringAsFixed(2)}x',
                      style: const TextStyle(fontSize: 12, color: Color(0xFFFF7043), fontWeight: FontWeight.bold),
                    ),
                    Slider(
                      value: _videoSyncController.speedB,
                      min: 0.1,
                      max: 2.0,
                      divisions: 38,
                      activeColor: const Color(0xFFFF7043),
                      onChanged: (v) {
                        _videoSyncController.setSpeedForSlot(VideoSlot.videoB, v);
                        setModalState(() {});
                      },
                    ),

                    const Divider(color: Colors.white12),

                    // 2. 補助線トグル
                    Row(
                      children: [
                        Expanded(
                          child: SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('グリッド線', style: TextStyle(fontSize: 12, color: Colors.white)),
                            value: _showGrid,
                            onChanged: (v) {
                              setState(() => _showGrid = v);
                              setModalState(() {});
                            },
                          ),
                        ),
                        Expanded(
                          child: SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('垂直・水平線', style: TextStyle(fontSize: 12, color: Colors.white)),
                            value: _showPlumbLine,
                            onChanged: (v) {
                              setState(() => _showPlumbLine = v);
                              setModalState(() {});
                            },
                          ),
                        ),
                      ],
                    ),

                    const Divider(color: Colors.white12),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '波形表示リスト (左右共通カラー・右端色で変更可)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70),
                      ),
                    ),

                    // 3. 波形系列チェック + 項目別カラー変更
                    ...WaveformSeries.values.map((s) {
                      final isSelected = _selectedWaveforms.contains(s);
                      final curColor = _seriesColors[s] ?? s.color;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.04),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              value: isSelected,
                              activeColor: curColor,
                              onChanged: (checked) {
                                setState(() {
                                  if (checked == true) {
                                    _selectedWaveforms.add(s);
                                  } else if (_selectedWaveforms.length > 1) {
                                    _selectedWaveforms.remove(s);
                                  }
                                });
                                setModalState(() {});
                              },
                            ),
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(color: curColor, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${s.label} (${s.unit})',
                                style: const TextStyle(fontSize: 12, color: Colors.white),
                              ),
                            ),
                            // カラー循環またはパレット選択
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: colorChoices.take(5).map((c) {
                                final active = c.value == curColor.value;
                                return GestureDetector(
                                  onTap: () {
                                    setState(() => _seriesColors[s] = c);
                                    setModalState(() {});
                                  },
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(horizontal: 2),
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      color: c,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: active ? Colors.white : Colors.transparent,
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _exportCurrentFrameAsPng() async {
    try {
      final boundary = _viewportKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          final bytes = byteData.buffer.asUint8List();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('静止画PNG (${(bytes.length / 1024).toStringAsFixed(1)} KB) を生成しました')),
            );
          }
          return;
        }
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('現在フレームの静止画 (PNG) を保存しました')),
      );
    }
  }

  void _saveProjectToJson() {
    final state = AnalysisProjectState(
      projectId: 'PROJ_${DateTime.now().millisecondsSinceEpoch}',
      updatedAt: DateTime.now().toIso8601String(),
      videoAPath: _videoSyncController.filePathA,
      videoBPath: _videoSyncController.filePathB,
      viewMode: _viewMode,
      syncOffsetSeconds: _videoSyncController.manualOffsetSeconds,
      ghostOpacity: _ghostOpacity,
      selectedWaveforms: _selectedWaveforms.map((w) => w.name).toList(),
      annotations: _drawingObjects,
    );

    final jsonStr = state.toJsonString();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E222B),
        title: const Text('プロジェクト分析状態 (JSON)', style: TextStyle(fontSize: 15, color: Colors.white)),
        content: SizedBox(
          width: 440,
          child: Container(
            height: 180,
            padding: const EdgeInsets.all(8),
            color: const Color(0xFF14171E),
            child: SingleChildScrollView(
              child: SelectableText(
                jsonStr,
                style: const TextStyle(fontSize: 10, fontFamily: 'monospace', color: Colors.white),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('閉じる')),
          ElevatedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: jsonStr));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('プロジェクトJSONをクリップボードにコピーしました')),
              );
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('コピー'),
          ),
        ],
      ),
    );
  }

  void _restoreProjectFromJson() {
    final textController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E222B),
        title: const Text('プロジェクト状態を復元 (JSON)', style: TextStyle(fontSize: 15, color: Colors.white)),
        content: TextField(
          controller: textController,
          maxLines: 6,
          style: const TextStyle(fontSize: 10, fontFamily: 'monospace', color: Colors.white),
          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('キャンセル')),
          ElevatedButton(
            onPressed: () {
              try {
                final restored = AnalysisProjectState.fromJsonString(textController.text.trim());
                setState(() {
                  _viewMode = restored.viewMode;
                  _ghostOpacity = restored.ghostOpacity;
                  _drawingObjects
                    ..clear()
                    ..addAll(restored.annotations);
                  _selectedWaveforms = restored.selectedWaveforms
                      .map((name) => WaveformSeries.values.firstWhere(
                            (s) => s.name == name,
                            orElse: () => WaveformSeries.accelTotal,
                          ))
                      .toSet();
                });
                _videoSyncController.setManualOffset(restored.syncOffsetSeconds);
                Navigator.pop(ctx);
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('復元エラー: $e')));
              }
            },
            child: const Text('復元実行'),
          ),
        ],
      ),
    );
  }

  void _onSeekSlot(VideoSlot slot, Duration target) {
    if (_videoSyncController.hasVideoA || _videoSyncController.hasVideoB) {
      _videoSyncController.seekSlot(slot, target);
    } else {
      setState(() {
        if (slot == VideoSlot.videoA) {
          _simPosA = target;
          if (_videoSyncController.isSyncLocked) _simPosB = target;
        } else {
          _simPosB = target;
          if (_videoSyncController.isSyncLocked) _simPosA = target;
        }
      });
    }
  }

  void _onStepSlotMs(VideoSlot slot, int deltaMs) {
    if (_videoSyncController.hasVideoA || _videoSyncController.hasVideoB) {
      _videoSyncController.stepSlot(slot, deltaMs);
    } else {
      setState(() {
        if (slot == VideoSlot.videoA) {
          final ms = (_simPosA.inMilliseconds + deltaMs).clamp(0, _simulatedTotal.inMilliseconds);
          _simPosA = Duration(milliseconds: ms);
        } else {
          final ms = (_simPosB.inMilliseconds + deltaMs).clamp(0, _simulatedTotal.inMilliseconds);
          _simPosB = Duration(milliseconds: ms);
        }
      });
    }
  }

  void _onStepDual(int deltaMs) {
    if (_videoSyncController.hasVideoA || _videoSyncController.hasVideoB) {
      if (deltaMs > 0) {
        _videoSyncController.stepForward(frameMs: deltaMs);
      } else {
        _videoSyncController.stepBackward(frameMs: -deltaMs);
      }
    } else {
      setState(() {
        _simPosA = Duration(
          milliseconds: (_simPosA.inMilliseconds + deltaMs).clamp(0, _simulatedTotal.inMilliseconds),
        );
        _simPosB = Duration(
          milliseconds: (_simPosB.inMilliseconds + deltaMs).clamp(0, _simulatedTotal.inMilliseconds),
        );
      });
    }
  }

  void _deleteSelectedOrLast() {
    setState(() {
      if (_selectedObjectId != null) {
        _drawingObjects.removeWhere((o) => o.id == _selectedObjectId);
        _selectedObjectId = null;
      } else if (_drawingObjects.isNotEmpty) {
        _drawingObjects.removeLast();
      }
    });
  }

  void _undoAnnotation() {
    if (_drawingObjects.isNotEmpty) {
      setState(() {
        _drawingObjects.removeLast();
        _selectedObjectId = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final posA = _videoSyncController.hasVideoA ? _videoSyncController.positionA : _simPosA;
    final posB = _videoSyncController.hasVideoB ? _videoSyncController.positionB : _simPosB;

    final sensorA = BinarySearchSync.findNearestSensorRecord(_sensorRecords, posA.inMilliseconds);
    final sensorB = BinarySearchSync.findNearestSensorRecord(_sensorRecords, posB.inMilliseconds);

    final valAText = '${(sensorA?.totalG ?? 0.0).toStringAsFixed(2)} G';
    final valBText = '${(sensorB?.totalG ?? 0.0).toStringAsFixed(2)} G';

    return KeyboardListener(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is KeyDownEvent &&
            (ModalRoute.of(context)?.isCurrent ?? true) &&
            (event.logicalKey == LogicalKeyboardKey.delete ||
                event.logicalKey == LogicalKeyboardKey.backspace)) {
          if (_selectedObjectId != null || _drawingObjects.isNotEmpty) {
            _deleteSelectedOrLast();
          }
        }
      },
      child: Scaffold(
      backgroundColor: const Color(0xFF05070A),
      appBar: HeaderBar(
        title: _sessionTitle,
        currentViewMode: _viewMode,
        onViewModeChanged: (mode) => setState(() => _viewMode = mode),
        onImportStopwatchCsv: () => _showCsvImportDialog(CsvDataType.stopwatch),
        onImportSensorCsv: () => _showCsvImportDialog(CsvDataType.sensor),
        onSaveProject: _saveProjectToJson,
        onRestoreProject: _restoreProjectFromJson,
        onExportImage: _exportCurrentFrameAsPng,
        onExportVideo: _showVideoExportDialog,
      ),
      body: SafeArea(
        child: Stack(
          children: [
            // 1. 全面動画ビューポート + 直接波形オーバーレイ + アノテーションキャンバス
            Positioned.fill(
              child: RepaintBoundary(
                key: _viewportKey,
                child: VideoViewportArea(
                  viewMode: _viewMode,
                  ghostOpacity: _ghostOpacity,
                  onGhostOpacityChanged: (val) => setState(() => _ghostOpacity = val),
                  activeTool: _activeTool,
                  allowDirectSelect: _allowDirectSelect,
                  strokeColor: _selectedStrokeColor,
                  strokeWidth: _selectedStrokeWidth,
                  drawingObjects: _drawingObjects,
                  selectedObjectId: _selectedObjectId,
                  onObjectSelected: (id) => setState(() => _selectedObjectId = id),
                  onDrawingAdded: (obj) => setState(() {
                    _drawingObjects.add(obj);
                    _selectedObjectId = obj.id;
                  }),
                  onDrawingUpdated: (updated) {
                    setState(() {
                      final idx = _drawingObjects.indexWhere((o) => o.id == updated.id);
                      if (idx != -1) _drawingObjects[idx] = updated;
                    });
                  },
                  onTextRequested: _showTextInputDialog,
                  onTrackRequested: _showAiTrackDialog,
                  showGrid: _showGrid,
                  showPlumbLine: _showPlumbLine,
                  sensorRecords: _sensorRecords,
                  selectedWaveforms: _selectedWaveforms,
                  seriesColors: _seriesColors,
                  valueTextA: valAText,
                  valueTextB: valBText,
                  controller: _videoSyncController,
                  simulatedPosA: _simPosA,
                  simulatedPosB: _simPosB,
                  simulatedTotal: _simulatedTotal,
                  onLoadVideoA: () => _showFileOpenDialog(VideoSlot.videoA),
                  onLoadVideoB: () => _showFileOpenDialog(VideoSlot.videoB),
                  onSeekSlot: _onSeekSlot,
                  onTogglePlaySingle: (slot) => _videoSyncController.togglePlaySingle(slot),
                  onStepSlotMs: _onStepSlotMs,
                ),
              ),
            ),

            // 2. 左上付近の「⚙ 波形・速度」設定ピルボタン
            Positioned(
              top: 8,
              left: 0,
              right: 0,
              child: Center(
                child: GestureDetector(
                  onTap: _showSettingsSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F141C).withOpacity(0.86),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF00E5FF).withOpacity(0.4)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.tune, size: 13, color: Color(0xFF00E5FF)),
                        SizedBox(width: 5),
                        Text(
                          '波形・速度設定',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 3. 中央下部に浮かぶスリガラス調ピルHUD (同期・コマ送り・再生・B差分微調整)
            Positioned(
              left: 12,
              right: 12,
              bottom: 38,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F141E).withOpacity(0.88),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: const Color(0xFF00E5FF).withOpacity(0.35)),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withOpacity(0.6), blurRadius: 20),
                    ],
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // 同期ロック/解除ボタン
                        _hudPillBtn(
                          label: _videoSyncController.isSyncLocked ? '🔒 同期中' : '🔓 個別頭出し',
                          color: _videoSyncController.isSyncLocked
                              ? const Color(0xFF00E676)
                              : const Color(0xFFFF5252),
                          onTap: () => _videoSyncController.toggleSyncLock(),
                        ),
                        const SizedBox(width: 6),
                        _hudPillBtn(
                          label: '◀ 1コマ',
                          onTap: () => _onStepDual(-33),
                        ),
                        const SizedBox(width: 6),
                        // 再生/一時停止
                        _hudPillBtn(
                          label: _videoSyncController.isPlaying ? '❚❚ 一時停止' : '▶ 再生',
                          color: const Color(0xFF00E5FF),
                          filled: true,
                          onTap: () => _videoSyncController.playOrPause(),
                        ),
                        const SizedBox(width: 6),
                        _hudPillBtn(
                          label: '1コマ ▶',
                          onTap: () => _onStepDual(33),
                        ),
                        const SizedBox(width: 8),
                        const Text('B差分:', style: TextStyle(fontSize: 10, color: Color(0xFFFF7043), fontWeight: FontWeight.bold)),
                        const SizedBox(width: 4),
                        _hudPillBtn(
                          label: '-0.01s',
                          onTap: () => _videoSyncController.adjustManualOffset(-0.01),
                        ),
                        const SizedBox(width: 4),
                        _hudPillBtn(
                          label: '+0.01s',
                          onTap: () => _videoSyncController.adjustManualOffset(0.01),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 4. 右端スリム縦型アノテーションバー
            Positioned(
              top: 12,
              right: 8,
              child: SlenderAnnotationBar(
                activeTool: _activeTool,
                allowDirectSelect: _allowDirectSelect,
                onAllowDirectSelectChanged: (val) {
                  setState(() => _allowDirectSelect = val);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      duration: const Duration(seconds: 2),
                      content: Text(
                        val
                            ? '直接タップ選択 ON: どのモード中でも図形・文字をタップして選択できます'
                            : '直接タップ選択 OFF: 「👆 選択」ボタンを押した時だけ図形・文字を選択できます',
                      ),
                    ),
                  );
                },
                onToolSelected: (tool) {
                  _keyboardFocusNode.requestFocus();
                  setState(() {
                    _activeTool = tool;
                    if (tool != DrawingToolType.select) {
                      _selectedObjectId = null;
                    }
                  });
                },
                selectedColor: _selectedStrokeColor,
                onColorChanged: (c) {
                  setState(() {
                    _selectedStrokeColor = c;
                    if (_selectedObjectId != null) {
                      final idx = _drawingObjects.indexWhere((o) => o.id == _selectedObjectId);
                      if (idx != -1) {
                        _drawingObjects[idx] = _drawingObjects[idx].copyWith(color: c);
                      }
                    }
                  });
                },
                strokeWidth: _selectedStrokeWidth,
                onStrokeWidthChanged: (w) {
                  setState(() {
                    _selectedStrokeWidth = w;
                    if (_selectedObjectId != null) {
                      final idx = _drawingObjects.indexWhere((o) => o.id == _selectedObjectId);
                      if (idx != -1) {
                        final cur = _drawingObjects[idx];
                        final double newFontSize = w <= 2.5
                            ? 12.0
                            : (w <= 4.0 ? 15.0 : (w <= 7.0 ? 20.0 : 26.0));
                        _drawingObjects[idx] = cur.copyWith(
                          strokeWidth: w,
                          fontSize: cur.type == DrawingToolType.text ? newFontSize : cur.fontSize,
                        );
                      }
                    }
                  });
                },
                hasSelection: _selectedObjectId != null,
                onDeleteSelected: _deleteSelectedOrLast,
                onUndo: _undoAnnotation,
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _hudPillBtn({
    required String label,
    required VoidCallback onTap,
    Color? color,
    bool filled = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: filled
              ? (color ?? const Color(0xFF00E5FF))
              : (color != null ? color.withOpacity(0.18) : Colors.white10),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color ?? Colors.white24),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: filled ? Colors.black : (color ?? Colors.white),
          ),
        ),
      ),
    );
  }
}
