// Product-image upload key/MIME helpers. No Firebase or network access needed.
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_provider_dashboard/api/worker_api_client.dart';

void main() {
  final uuidV4Pattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  test('product upload keys use a secure UUID v4 filename', () {
    const nonce = '123e4567-e89b-42d3-a456-426614174000';
    final key = productUploadKey('provider-1', 'png', nonce: nonce);
    expect(key, 'products/provider-1/$nonce.png');

    final generated = productUploadKey('provider 1', 'JPEG');
    final segments = generated.split('/');
    expect(segments, hasLength(3));
    expect(segments.take(2).toList(), ['products', 'provider1']);
    expect(segments.last, endsWith('.jpeg'));
    final filename = segments.last.substring(0, segments.last.length - 5);
    expect(uuidV4Pattern.hasMatch(filename), isTrue, reason: generated);
    expect(isProductUploadUuidV4(filename), isTrue);
  });

  test('generated product UUIDs are v4 and unique', () {
    final first = newProductUploadUuid();
    final second = newProductUploadUuid();
    expect(uuidV4Pattern.hasMatch(first), isTrue);
    expect(uuidV4Pattern.hasMatch(second), isTrue);
    expect(first, isNot(second));
    expect(
      () => productUploadKey('provider-1', 'jpg', nonce: 'not-a-uuid'),
      throwsArgumentError,
    );
  });

  test('MIME detection uses the bytes sent to the presigned PUT', () {
    expect(detectImageMimeType(<int>[0xFF, 0xD8, 0xFF]), 'image/jpeg');
    expect(
      detectImageMimeType(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
      'image/png',
    );
    expect(
      detectImageMimeType(<int>[0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]),
      'image/webp',
    );
    expect(detectImageMimeType(const <int>[], fallback: 'image/heic'), 'image/heic');
  });
}
