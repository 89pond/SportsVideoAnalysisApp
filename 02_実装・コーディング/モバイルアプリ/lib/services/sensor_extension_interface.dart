import 'package:flutter/widgets.dart';

/// ステップ3（加速度センサー連携）を後から差し込むための拡張インターフェース
/// ステップ1の動画再生エンジンには一切負荷をかけず、必要な時だけ接続できる設計
abstract class SensorExtensionSlot {
  /// センサーデータ読み込み済みか
  bool get hasSensorData;

  /// 指定時刻(ms)のセンサーオーバーレイウィジェットを構築（未接続時はnull）
  Widget? buildVideoOverlay({
    required int slotIndex,
    required Duration currentPosition,
  });

  /// センサーデータ取り込みダイアログを開く
  Future<void> openImportDialog(BuildContext context);
}

/// ステップ2（図形・丸・テキスト描画）を後から差し込むための拡張インターフェース
abstract class AnnotationExtensionSlot {
  /// 描画オーバーレイウィジェットを構築（未接続時はnull）
  Widget? buildCanvasOverlay({
    required Duration positionA,
    required Duration positionB,
  });

  /// 描画ツールバーを構築（未接続時はnull）
  Widget? buildToolbar();
}
