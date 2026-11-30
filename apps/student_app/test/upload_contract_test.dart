// Upload contract tests: presigned PUTs must never carry the Firebase token,
// must match the signed Content-Type, and must return the Worker's public URL.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_student_app/services/profile_repository.dart';
import 'package:uniqalbi_student_app/services/uniqsnap_service.dart';
import 'package:uniqalbi_student_app/utils/app_helpers.dart';

const publicUrl = 'https://cdn.example.test/profiles/user-1/avatar.jpg';
const uploadUrl = 'https://r2.example.test/put?signature=abc';

void main() {
  late RecordingAdapter adapter;
  late ApiClient client;

  setUp(() {
    adapter = RecordingAdapter();
    client = ApiClient(
      baseUrl: 'https://api.example.test',
      tokenProvider: () async => 'firebase-token',
    );
    client.dio.httpClientAdapter = adapter;
  });

  group('ProfileRepository.uploadAvatar', () {
    test('uses a UUID key, skips auth and persists the Worker public URL', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'uploadUrl': uploadUrl,
          'publicUrl': publicUrl,
        },
      });
      adapter.enqueueJson(<String, dynamic>{'ok': true});
      final bytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 1]);

      final result = await ProfileRepository(client).uploadAvatar('user-1', bytes, 'image/jpeg');

      expect(result, publicUrl);
      expect(adapter.requests, hasLength(2));
      final authRequest = adapter.requests.first;
      expect(authRequest.method, 'POST');
      expect(authRequest.path, '/api/storage/upload-auth');
      final key = (authRequest.data as Map)['key'] as String;
      final segments = key.split('/');
      expect(segments[0], 'profiles');
      expect(segments[1], 'user-1');
      expect(isUploadUuidV4(segments.last.substring(0, segments.last.length - 4)), isTrue);
      expect((authRequest.data as Map)['contentType'], 'image/jpeg');

      final put = adapter.requests.last;
      expect(put.method, 'PUT');
      expect(put.uri.toString(), uploadUrl);
      expect(put.extra['skipAuth'], isTrue);
      expect(put.headers['Authorization'], isNull);
      expect(put.headers['Content-Type'], 'image/jpeg');
      expect(put.data, bytes);
    });

    test('reports presigned PUT failures instead of returning a URL', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'uploadUrl': uploadUrl,
          'publicUrl': publicUrl,
        },
      });
      adapter.enqueueJson(<String, dynamic>{'error': 'expired'}, statusCode: 403);

      expect(
        ProfileRepository(client).uploadAvatar(
          'user-1',
          Uint8List.fromList(<int>[1, 2, 3]),
          'image/jpeg',
        ),
        throwsA(isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('Avatar upload failed'),
        )),
      );
    });

    test('forwards upload progress', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'uploadUrl': uploadUrl,
          'publicUrl': publicUrl,
        },
      });
      adapter.enqueueJson(<String, dynamic>{'ok': true});

      await ProfileRepository(client).uploadAvatar(
        'user-1',
        Uint8List.fromList(<int>[1, 2, 3]),
        'image/jpeg',
        onSendProgress: (_, __) {},
      );

      expect(adapter.requests.last.onSendProgress, isNotNull);
    });
  });

  group('UniqSnapService.uploadBytes', () {
    test('sends the signed Content-Type and no Firebase Authorization', () async {
      adapter.enqueueJson(<String, dynamic>{'ok': true});

      await UniqSnapService(client).uploadBytes(
        uploadUrl,
        Uint8List.fromList(<int>[0x52, 0x49, 0x46, 0x46]),
        'image/webp',
      );

      final put = adapter.requests.single;
      expect(put.method, 'PUT');
      expect(put.uri.toString(), uploadUrl);
      expect(put.extra['skipAuth'], isTrue);
      expect(put.headers['Authorization'], isNull);
      expect(put.headers['Content-Type'], 'image/webp');
    });
  });

  group('UniqSnapService university contract', () {
    test('upload-auth and createSnap never send a recipientId', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'snapId': 'snap-1',
          'key': 'uniqsnap/uni-1/user-1/snap-1.jpg',
          'uploadUrl': uploadUrl,
        },
      });
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'id': 'snap-1',
          'status': 'active',
          'expiresAt': '2026-12-01T10:00:00.000Z',
        },
      });
      final service = UniqSnapService(client);

      final auth = await service.requestUploadAuth(
        mediaType: 'photo',
        sizeBytes: 2048,
        mimeType: 'image/jpeg',
      );
      final created = await service.createSnap(
        snapId: 'snap-1',
        key: '${auth['key']}',
        mediaType: 'photo',
        sizeBytes: 2048,
      );

      expect(auth['snapId'], 'snap-1');
      expect(created['status'], 'active');
      final authBody = adapter.requests.first.data as Map<String, dynamic>;
      final createBody = adapter.requests.last.data as Map<String, dynamic>;
      expect(authBody, isNot(containsPair('recipientId', anything)));
      expect(authBody, containsPair('mediaType', 'photo'));
      expect(authBody, containsPair('mimeType', 'image/jpeg'));
      expect(createBody, isNot(containsPair('recipientId', anything)));
      expect(createBody, containsPair('snapId', 'snap-1'));
    });

    test('windowStatus and feed call the university endpoints', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'key': '2026-11-30',
          'label': 'Study day',
          'remaining': 3,
          'limit': 3,
        },
      });
      adapter.enqueueJson(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{
            'id': 'snap-1',
            'senderId': 'user-2',
            'mediaType': 'photo',
            'viewedByMe': false,
            'isOwn': false,
          },
        ],
      });
      final service = UniqSnapService(client);

      final status = await service.windowStatus();
      final feed = await service.feed();

      expect(status['remaining'], 3);
      expect(feed.single['senderId'], 'user-2');
      expect(adapter.requests.map((request) => request.path), <String>[
        '/api/uniqsnap/window-status',
        '/api/uniqsnap/feed',
      ]);
    });

    test('getInbox is a feed alias', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{'id': 'snap-9'},
        ],
      });
      final inbox = await UniqSnapService(client).getInbox();

      expect(inbox.single['id'], 'snap-9');
      expect(adapter.requests.single.path, '/api/uniqsnap/feed');
    });

    test('a 409 open maps to the already-viewed exception', () async {
      adapter.enqueueJson(<String, dynamic>{'error': 'already viewed'}, statusCode: 409);

      expect(
        UniqSnapService(client).openSnap('snap-1'),
        throwsA(isA<UniqSnapAlreadyViewedException>()),
      );
    });
  });
}

class RecordingAdapter implements HttpClientAdapter {
  static const Map<String, List<String>> _jsonHeaders = <String, List<String>>{
    'content-type': <String>['application/json'],
  };

  final List<RequestOptions> requests = <RequestOptions>[];
  final List<ResponseBody> _responses = <ResponseBody>[];

  void enqueueJson(Object body, {int statusCode = 200}) {
    _responses.add(
      ResponseBody.fromString(
        jsonEncode(body),
        statusCode,
        headers: _jsonHeaders,
      ),
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (_responses.isEmpty) {
      return ResponseBody.fromString('{}', 200, headers: _jsonHeaders);
    }
    return _responses.removeAt(0);
  }

  @override
  void close({bool force = false}) {}
}
