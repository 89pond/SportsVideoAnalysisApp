import 'package:flutter/foundation.dart';
import '../models/view_mode.dart';

/// MP4エクスポート解像度プリセット
enum ExportResolution {
  hd720('1280x720 (HD / 軽量共有向け)', 1280, 720),
  fhd1080('1920x1080 (Full HD / 高画質)', 1920, 1080);

  final String label;
  final int width;
  final int height;
  const ExportResolution(this.label, this.width, this.height);
}

/// 指導動画エクスポート設定
class VideoExportConfig {
  final String outputFileName;
  final ExportResolution resolution;
  final int fps;
  final bool includeWaveformOverlay;
  final bool includeAnnotationsAndAi;
  final bool includeCoachVoice;
  final ViewMode viewMode;
  final double syncOffsetSeconds;
  final String? videoAPath;
  final String? videoBPath;

  const VideoExportConfig({
    required this.outputFileName,
    this.resolution = ExportResolution.fhd1080,
    this.fps = 30,
    this.includeWaveformOverlay = true,
    this.includeAnnotationsAndAi = true,
    this.includeCoachVoice = false,
    this.viewMode = ViewMode.splitHorizontal,
    this.syncOffsetSeconds = 0.0,
    this.videoAPath,
    this.videoBPath,
  });
}

/// 指導動画エクスポート結果
class VideoExportResult {
  final bool success;
  final String outputPath;
  final List<String> ffmpegArgs;
  final String summary;

  const VideoExportResult({
    required this.success,
    required this.outputPath,
    required this.ffmpegArgs,
    required this.summary,
  });
}

/// FFmpeg 2画面合成・オーバーレイ用コマンドビルダー
class FfmpegExportCommandBuilder {
  static List<String> buildArgs(VideoExportConfig config, {String? overlayPngPath}) {
    final inA = config.videoAPath ?? 'video_a.mp4';
    final inB = config.videoBPath ?? 'video_b.mp4';
    final halfW = config.resolution.width ~/ 2;
    final h = config.resolution.height;

    final args = <String>[
      '-y',
      '-i', inA,
      if (config.syncOffsetSeconds != 0.0) ...['-itsoffset', config.syncOffsetSeconds.toStringAsFixed(3)],
      '-i', inB,
    ];

    if (overlayPngPath != null) {
      args.addAll(['-i', overlayPngPath]);
    }

    // 2画面横並び合成 + 波形・アノテーションオーバーレイフィルター
    final buffer = StringBuffer();
    if (config.viewMode == ViewMode.single) {
      buffer.write('[0:v]scale=${config.resolution.width}:$h:force_original_aspect_ratio=decrease,'
          'pad=${config.resolution.width}:$h:(ow-iw)/2:(oh-ih)/2[base];');
    } else {
      buffer.write('[0:v]scale=$halfW:$h:force_original_aspect_ratio=decrease,'
          'pad=$halfW:$h:(ow-iw)/2:(oh-ih)/2[va];');
      buffer.write('[1:v]scale=$halfW:$h:force_original_aspect_ratio=decrease,'
          'pad=$halfW:$h:(ow-iw)/2:(oh-ih)/2[vb];');
      buffer.write('[va][vb]hstack=inputs=2[base];');
    }

    if (overlayPngPath != null) {
      buffer.write('[base][2:v]overlay=0:0[vout]');
    } else {
      buffer.write('[base]null[vout]');
    }

    args.addAll([
      '-filter_complex', buffer.toString(),
      '-map', '[vout]',
      '-r', '${config.fps}',
      '-c:v', 'libx264',
      '-pix_fmt', 'yuv420p',
      '-preset', 'fast',
      config.outputFileName,
    ]);

    return args;
  }
}

/// 指導動画（MP4）録画・書き出しパイプラインサービス
class VideoExportService {
  Future<VideoExportResult> exportFeedbackVideo({
    required VideoExportConfig config,
    required int annotationCount,
    required int waveformCount,
    ValueChanged<double>? onProgress,
  }) async {
    final ffmpegArgs = FfmpegExportCommandBuilder.buildArgs(
      config,
      overlayPngPath: (config.includeWaveformOverlay || config.includeAnnotationsAndAi)
          ? 'overlay_hud_annotations.png'
          : null,
    );

    // エンコード進行シミュレーション（実機ではFFmpegKitコールバックと連動）
    for (int step = 1; step <= 10; step++) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      onProgress?.call(step / 10.0);
    }

    final summary = '解像度: ${config.resolution.width}x${config.resolution.height} @ ${config.fps}fps\n'
        '波形オーバーレイ: ${config.includeWaveformOverlay ? "$waveformCount系列を重畳" : "なし"}\n'
        '描画・AI追尾: ${config.includeAnnotationsAndAi ? "$annotationCount件を重畳" : "なし"}\n'
        '保存ファイル: ${config.outputFileName}';

    return VideoExportResult(
      success: true,
      outputPath: config.outputFileName,
      ffmpegArgs: ffmpegArgs,
      summary: summary,
    );
  }
}
