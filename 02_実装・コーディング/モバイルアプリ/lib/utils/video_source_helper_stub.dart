import 'dart:typed_data';

/// ネイティブ環境用：ファイルパスをそのまま返す
String? createPlayableVideoUri({
  String? path,
  Uint8List? bytes,
  String? extension,
}) {
  return path;
}
