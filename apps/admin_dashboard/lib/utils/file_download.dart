// Platform-adaptive file download used by admin exports.
export 'file_download_stub.dart' if (dart.library.html) 'file_download_web.dart';
