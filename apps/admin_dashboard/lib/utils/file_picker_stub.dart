// Non-web stub. The admin dashboard is deployed as a web app.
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
  throw UnsupportedError('Image picking is only available on web in the admin dashboard');
}
