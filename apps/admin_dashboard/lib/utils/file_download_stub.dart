// Stub for non-web platforms.
import 'dart:typed_data';

Future<void> downloadBytes(String filename, Uint8List bytes, String mimeType) async {
  throw UnsupportedError('Download is only available on web in the admin dashboard');
}
