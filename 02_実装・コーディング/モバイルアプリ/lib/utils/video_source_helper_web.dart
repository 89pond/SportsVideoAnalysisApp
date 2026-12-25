// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

/// Web環境用：選択されたファイルのバイト列からBlob URLを生成する
String? createPlayableVideoUri({
  String? path,
  Uint8List? bytes,
  String? extension,
}) {
  if (bytes != null && bytes.isNotEmpty) {
    final mime = switch ((extension ?? '').toLowerCase()) {
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      'avi' => 'video/x-msvideo',
      _ => 'video/mp4',
    };
    final blob = html.Blob([bytes], mime);
    return html.Url.createObjectUrlFromBlob(blob);
  }
  return path;
}
