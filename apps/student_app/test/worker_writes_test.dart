// Verifies that every student form sends a Worker request with contract-safe
// ids (never a direct Firestore write or placeholder university).
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_student_app/data/local/memory_offline_store.dart';
import 'package:uniqalbi_student_app/data/local/offline_cache.dart';
import 'package:uniqalbi_student_app/services/accommodation_service.dart';
import 'package:uniqalbi_student_app/services/coming_soon_service.dart';
import 'package:uniqalbi_student_app/services/healthcare_service.dart';
import 'package:uniqalbi_student_app/services/jobs_service.dart';
import 'package:uniqalbi_student_app/services/profile_repository.dart';
import 'package:uniqalbi_student_app/services/transport_service.dart';

class _RecordedRequest {
  _RecordedRequest(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, dynamic> body;
}

class _RecordingAdapter implements HttpClientAdapter {
  final List<_RecordedRequest> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(_RecordedRequest(options.method, options.path, await _decodeBody(options, requestStream)));
    return ResponseBody.fromString(
      jsonEncode({'data': {'id': 'created-1', 'status': 'ok', 'uploadUrl': 'https://r2.example/upload'}}),
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  Future<Map<String, dynamic>> _decodeBody(RequestOptions options, Stream<Uint8List>? stream) async {
    Object? raw = options.data;
    if (raw is String) return jsonDecode(raw) as Map<String, dynamic>;
    if (raw is Uint8List) return jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (stream != null) {
      final bytes = await stream.fold<Uint8List>(Uint8List(0), (previous, element) {
        final next = Uint8List(previous.length + element.length);
        next.setAll(0, previous);
        next.setAll(previous.length, element);
        return next;
      });
      if (bytes.isNotEmpty) return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    }
    return <String, dynamic>{};
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _RecordingAdapter adapter;
  late OfflineCache cache;
  late ApiClient api;

  setUp(() {
    adapter = _RecordingAdapter();
    api = ApiClient(baseUrl: 'http://test', tokenProvider: () async => null);
    api.dio.httpClientAdapter = adapter;
    cache = OfflineCache(store: MemoryOfflineStore(), api: api);
  });

  _RecordedRequest last() => adapter.requests.last;

  test('transport booking posts real schedule, seats and university to Worker', () async {
    await TransportService(cache).createBooking({
      'scheduleId': 'sched-1',
      'seats': [2, 3],
      'universityId': 'uni-1',
    });
    expect(last().method, 'POST');
    expect(last().path, endsWith('/api/transport/bookings'));
    expect(last().body, {'scheduleId': 'sched-1', 'seats': [2, 3], 'universityId': 'uni-1'});
  });

  test('accommodation request posts listing id and message to Worker', () async {
    await AccommodationService(cache).createRequest({'listingId': 'listing-1', 'message': 'Interested'});
    expect(last().method, 'POST');
    expect(last().path, endsWith('/api/accommodation/requests'));
    expect(last().body, {'listingId': 'listing-1', 'message': 'Interested'});
  });

  test('appointment posts provider, university and scheduledAt to Worker', () async {
    await HealthcareService(cache).createAppointment({
      'providerId': 'provider-1',
      'universityId': 'uni-1',
      'scheduledAt': '2026-02-03T09:30:00.000Z',
      'notes': '',
    });
    expect(last().path, endsWith('/api/healthcare/appointments'));
    expect(last().body['providerId'], 'provider-1');
    expect(last().body['universityId'], 'uni-1');
    expect(last().body['scheduledAt'], '2026-02-03T09:30:00.000Z');
  });

  test('job application posts to the specific job route', () async {
    await JobsService(cache).apply('job-1', cvUrl: 'https://cv.example/a.pdf', coverLetter: 'Hi');
    expect(last().path, endsWith('/api/jobs/job-1/apply'));
    expect(last().body['jobId'], 'job-1');
    expect(last().body['cvUrl'], 'https://cv.example/a.pdf');
  });

  test('coming-soon waitlist uses the public Worker route with a normalised email', () async {
    await ComingSoonService(api, cache).joinWaitlist(serviceKey: 'kalbi_ai', email: ' Student@Example.edu ');
    expect(last().path, endsWith('/coming-soon/kalbi_ai/waitlist'));
    expect(last().body, {'serviceKey': 'kalbi_ai', 'email': 'student@example.edu'});
  });

  test('profile patch uses /api/me with only allowed fields', () async {
    await ProfileRepository(api).updateProfile('student-1', displayName: 'Ada', removePhoto: true);
    expect(last().method, 'PATCH');
    expect(last().path, endsWith('/api/me'));
    expect(last().body, {'displayName': 'Ada', 'photoUrl': null});
  });
}
