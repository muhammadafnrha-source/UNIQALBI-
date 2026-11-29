// Web implementation: uses a hidden <input type="file"> element.
import 'dart:async';
// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';

class PickedImage {
  const PickedImage({
    required this.name,
    required this.contentType,
    required this.sizeBytes,
    required this.bytes,
  });

  final String name;
  final String contentType;
  final int sizeBytes;
  final List<int> bytes;
}

Future<PickedImage?> pickImage() async {
  final input = html.FileUploadInputElement()
    ..accept = 'image/jpeg,image/png,image/webp'
    ..multiple = false;
  html.document.body?.children.add(input);
  final completer = Completer<PickedImage?>();

  void finish(PickedImage? value) {
    if (!completer.isCompleted) completer.complete(value);
    input.remove();
  }

  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.isEmpty) {
      finish(null);
      return;
    }
    final file = files.first;
    final reader = html.FileReader();
    reader.readAsArrayBuffer(file);
    reader.onLoadEnd.listen((_) {
      final result = reader.result;
      if (result is! Uint8List) {
        finish(null);
        return;
      }
      finish(PickedImage(
        name: file.name,
        contentType: file.type.isEmpty ? 'application/octet-stream' : file.type,
        sizeBytes: file.size,
        bytes: result,
      ));
    });
    reader.onError.listen((_) => finish(null));
  });
  input.click();
  return completer.future;
}
