// Client-side image compression before uploading a UniqSnap.
import 'dart:math';
import 'dart:typed_data';
import 'package:image/image.dart' as img;

class MediaCompressor {
  const MediaCompressor();

  /// Resize (preserving aspect ratio) and JPEG-encode the image.
  /// Returns the original bytes when they are already smaller than the result.
  Future<Uint8List> compressImage(
    Uint8List bytes, {
    int maxWidth = 1280,
    int maxHeight = 1280,
    int quality = 82,
  }) async {
    if (bytes.isEmpty) throw const FormatException('Empty image');
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('Unsupported image format');

    img.Image working = decoded;
    final scale = min(maxWidth / decoded.width, maxHeight / decoded.height);
    if (scale < 1) {
      final w = max(1, (decoded.width * scale).round());
      final h = max(1, (decoded.height * scale).round());
      working = img.copyResize(decoded, width: w, height: h);
    }
    final encoded = Uint8List.fromList(img.encodeJpg(working, quality: quality));
    return encoded.length < bytes.length ? encoded : bytes;
  }
}

const mediaCompressor = MediaCompressor();
