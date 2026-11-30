import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_admin_dashboard/services/admin_api.dart';
import 'package:uniqalbi_admin_dashboard/services/admin_auth.dart';
import 'package:uniqalbi_admin_dashboard/utils/admin_page_logic.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

const String testUploadUuid = '123e4567-e89b-12d3-a456-426614174000';

void main() {
  group('AdminApi typed Worker calls', () {
    late RecordingAdapter adapter;
    late AdminApi api;

    setUp(() {
      adapter = RecordingAdapter();
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        tokenProvider: () async => 'test-token',
      );
      client.dio.httpClientAdapter = adapter;
      api = AdminApi(client);
    });

    test('createBanner posts the payload to /admin/banners', () async {
      adapter.enqueueJson(<String, dynamic>{'data': <String, dynamic>{'id': 'banner-1'}});

      final result = await api.createBanner(<String, dynamic>{
        'title': 'Welcome',
        'universityIds': <String>['uni-a'],
      });

      expect(result['id'], 'banner-1');
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/admin/banners');
      expect(
        request.data,
        equals(<String, dynamic>{
          'title': 'Welcome',
          'universityIds': <String>['uni-a'],
        }),
      );
    });

    test('moderationQueue sends queue, status and university filters', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{'id': 'report-1', 'status': 'pending'},
        ],
      });

      final items = await api.moderationQueue(
        'reports',
        status: 'pending',
        universityId: 'uni-a',
      );

      expect(items.single['id'], 'report-1');
      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/admin/moderation/reports');
      expect(
        request.queryParameters,
        equals(<String, dynamic>{'universityId': 'uni-a', 'status': 'pending'}),
      );
    });

    test('updateRole sends userId, role and permissions in one patch', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{'userId': 'user-1'},
      });

      await api.updateRole(
        userId: 'user-1',
        role: roleContentModerator,
        permissions: <String, dynamic>{'moderation': true},
      );

      final request = adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '/admin/roles');
      expect(
        request.data,
        equals(<String, dynamic>{
          'userId': 'user-1',
          'role': 'content_moderator',
          'permissions': <String, dynamic>{'moderation': true},
        }),
      );
    });

    test('createProvider posts body and returns one-time temporary password', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'uid': 'provider-1',
          'status': 'pending',
          'approved': false,
          'temporaryPassword': 'TempPass123!',
        },
      });

      final result = await api.createProvider(
        email: 'provider@example.test',
        displayName: 'Provider One',
        phone: '0771234567',
        universityId: 'uni-a',
        serviceCategoryKeys: <String>['food'],
        temporaryPassword: 'TempPass123!',
      );

      expect(result['uid'], 'provider-1');
      expect(result['temporaryPassword'], 'TempPass123!');
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/admin/providers');
      expect(
        request.data,
        equals(<String, dynamic>{
          'email': 'provider@example.test',
          'displayName': 'Provider One',
          'phone': '0771234567',
          'universityId': 'uni-a',
          'serviceCategoryKeys': <String>['food'],
          'temporaryPassword': 'TempPass123!',
        }),
      );
    });

    test('getOrders sends unified filters and parses order summaries', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{
            'id': 'order-1',
            'collection': 'food_orders',
            'serviceKey': 'food',
            'universityId': 'uni-a',
            'status': 'completed',
            'totalMinor': 1250,
            'currency': 'LKR',
            'itemCount': 2,
          },
        ],
        'meta': <String, dynamic>{'universityId': 'uni-a'},
      });

      final orders = await api.getOrders(
        serviceKey: 'food',
        universityId: 'uni-a',
        status: 'completed',
        categoryId: 'lunch',
      );

      expect(orders.single['id'], 'order-1');
      expect(orders.single['totalMinor'], 1250);
      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/admin/orders');
      expect(
        request.queryParameters,
        equals(<String, dynamic>{
          'serviceKey': 'food',
          'universityId': 'uni-a',
          'status': 'completed',
          'categoryId': 'lunch',
          'limit': 100,
        }),
      );
    });

    test('order status and archive use the audited Worker endpoints', () async {
      adapter.enqueueJson(<String, dynamic>{'data': <String, dynamic>{'id': 'order-1'}});
      await api.updateOrderStatus('food_orders', 'order-1', 'completed');
      var request = adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '/admin/orders/food_orders/order-1/status');
      expect(request.data, equals(<String, dynamic>{'status': 'completed'}));

      adapter.enqueueJson(<String, dynamic>{});
      await api.archiveOrder('transport_orders', 'order 2');
      request = adapter.requests.last;
      expect(request.method, 'POST');
      expect(request.path, '/admin/orders/transport_orders/order%202/archive');
    });

    test('createOrdersAdmin omits empty password and returns minted credential', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'uid': 'oa-1',
          'email': 'orders@example.test',
          'role': 'orders_admin',
          'universityId': 'uni-a',
          'temporaryPassword': 'Minted123!',
        },
      });

      final result = await api.createOrdersAdmin(
        email: 'orders@example.test',
        displayName: 'Orders One',
        universityId: 'uni-a',
        temporaryPassword: '',
      );

      expect(result['temporaryPassword'], 'Minted123!');
      final request = adapter.requests.single;
      expect(request.path, '/admin/orders-admins');
      expect(request.data, equals(<String, dynamic>{
        'email': 'orders@example.test',
        'displayName': 'Orders One',
        'universityId': 'uni-a',
      }));
    });

    test('orders admins list, status and password reset use typed endpoints', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{'uid': 'oa-1', 'role': 'orders_admin', 'status': 'active'},
        ],
      });
      final admins = await api.listOrdersAdmins(universityId: 'uni-a', status: 'active');
      expect(admins.single['uid'], 'oa-1');
      expect(adapter.requests.single.path, '/admin/orders-admins');
      expect(
        adapter.requests.single.queryParameters,
        equals(<String, dynamic>{'universityId': 'uni-a', 'status': 'active'}),
      );

      adapter.enqueueJson(<String, dynamic>{'data': <String, dynamic>{'uid': 'oa-1'}});
      await api.setOrdersAdminStatus('oa-1', 'suspended');
      expect(adapter.requests.last.method, 'PATCH');
      expect(adapter.requests.last.path, '/admin/orders-admins/oa-1');
      expect(adapter.requests.last.data, equals(<String, dynamic>{'status': 'suspended'}));

      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{'temporaryPassword': 'Reset123!'},
      });
      final reset = await api.resetOrdersAdminPassword('oa-1');
      expect(reset['temporaryPassword'], 'Reset123!');
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, '/admin/orders-admins/oa-1/reset-password');
    });

    test('getConfig unwraps Worker values and scopes by university', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'id': 'global',
          'key': 'app',
          'version': 2,
          'status': 'active',
          'values': <String, dynamic>{
            'maintenance': <String, dynamic>{'booleanValue': true},
            'maxBanners': <String, dynamic>{'integerValue': '12'},
            'tags': <String, dynamic>{
              'arrayValue': <String, dynamic>{
                'values': <dynamic>[
                  <String, dynamic>{'stringValue': 'web'},
                ],
              },
            },
          },
          'updatedBy': 'admin-1',
        },
      });

      final values = await api.getConfig('app', universityId: 'uni-a');

      expect(values['maintenance'], isTrue);
      expect(values['maxBanners'], 12);
      expect(values['tags'], equals(<dynamic>['web']));
      expect(values.containsKey('version'), isFalse);
      expect(values.containsKey('updatedBy'), isFalse);
      final request = adapter.requests.single;
      expect(request.path, '/admin/config/app');
      expect(request.queryParameters, equals(<String, dynamic>{'universityId': 'uni-a'}));
    });

    test('getConfig still accepts raw Firestore fields payloads', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'fields': <String, dynamic>{
            'maintenance': <String, dynamic>{'booleanValue': false},
          },
        },
      });

      final values = await api.getConfig('login');

      expect(values['maintenance'], isFalse);
    });

    test('saveConfig sends the raw values body expected by the Worker', () async {
      adapter.enqueueJson(<String, dynamic>{'data': <String, dynamic>{'ok': true}});

      await api.saveConfig(
        'app',
        <String, dynamic>{'limit': 5, 'enabled': true},
        universityId: 'uni-a',
      );

      final request = adapter.requests.single;
      expect(request.method, 'PUT');
      expect(request.path, '/admin/config/app');
      final data = request.data as Map;
      expect(data['values'], equals(<String, dynamic>{'limit': 5, 'enabled': true}));
      expect(data['universityId'], 'uni-a');
      expect(data.containsKey('fields'), isFalse);
    });

    test('listConfigKeys falls back to canonical sections when the index is absent', () async {
      adapter.enqueueJson(
        <String, dynamic>{'error': <String, dynamic>{'message': 'Not found'}},
        statusCode: 404,
      );

      final keys = await api.listConfigKeys();

      expect(keys, AdminApi.defaultConfigKeys);
      expect(adapter.requests.single.path, '/admin/config');
    });

    test('requestBannerUpload requests a strictly-prefixed UUID key', () async {
      final key = 'banners/user-1/$testUploadUuid.png';
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'uploadUrl': 'https://r2.example.test/put?signature=abc',
          'key': key,
          'bucket': 'public',
          'publicUrl': 'https://cdn.example.test/$key?signature=abc',
        },
      });

      final ticket = await api.requestBannerUpload(
        uid: 'user-1',
        contentType: 'image/png',
        sizeBytes: 42,
        nonce: testUploadUuid,
      );

      expect(ticket.key, key);
      expect(ticket.bucket, 'public');
      expect(ticket.publicUrl, 'https://cdn.example.test/$key');
      final request = adapter.requests.single;
      expect(request.path, '/api/storage/upload-auth');
      expect((request.data as Map).containsKey('bucket'), isFalse);
      expect(request.data, containsPair('key', key));
      expect(request.data, containsPair('contentType', 'image/png'));
      expect(request.data, containsPair('sizeBytes', 42));
    });

    test('requestBannerUpload rejects a response without a public URL', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'uploadUrl': 'https://r2.example.test/put?signature=abc',
          'key': 'banners/user-1/$testUploadUuid.png',
          'bucket': 'public',
        },
      });

      expect(
        () => api.requestBannerUpload(
          uid: 'user-1',
          contentType: 'image/png',
          sizeBytes: 42,
          nonce: testUploadUuid,
        ),
        throwsStateError,
      );
    });

    test('uploadBytes never forwards the admin token to presigned R2', () async {
      adapter.enqueueJson(<String, dynamic>{'ok': true});

      await api.uploadBytes(
        uploadUrl: 'https://r2.example.test/put',
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
        contentType: 'image/png',
      );

      final request = adapter.requests.single;
      expect(request.uri.toString(), 'https://r2.example.test/put');
      expect(request.extra['skipAuth'], isTrue);
      expect(request.headers['Authorization'], isNull);
      expect(request.data, isA<Uint8List>());
    });

    test('uploadBytes forwards progress without forwarding the token', () async {
      adapter.enqueueJson(<String, dynamic>{'ok': true});

      await api.uploadBytes(
        uploadUrl: 'https://r2.example.test/put',
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
        contentType: 'image/png',
        onSendProgress: (_, __) {},
      );

      final request = adapter.requests.single;
      expect(request.extra['skipAuth'], isTrue);
      expect(request.headers['Authorization'], isNull);
      expect(request.headers['Content-Type'], 'image/png');
      expect(request.onSendProgress, isNotNull);
    });

    test('removePublicAsset path-encodes each storage key segment', () async {
      adapter.enqueueJson(<String, dynamic>{});

      await api.removePublicAsset('banners/user-1/my banner.png');

      expect(
        adapter.requests.single.path,
        '/api/storage/public/banners/user-1/my%20banner.png',
      );
    });
  });

  group('Banner upload helpers', () {
    test('builds and validates the contract key prefix', () {
      final key = bannerUploadKey('user-123', 'png', nonce: testUploadUuid);

      expect(key, 'banners/user-123/$testUploadUuid.png');
      expect(isBannerUploadKeyValid(key, 'user-123'), isTrue);
      expect(isBannerUploadKeyValid(key, 'other-user'), isFalse);
      expect(isBannerUploadKeyValid('banners/user-123/abc.gif', 'user-123'), isFalse);
      expect(
        isBannerUploadKeyValid('banners/user-123/$testUploadUuid/nested.png', 'user-123'),
        isFalse,
      );
      expect(
        () => bannerUploadKey('user-123', 'png', nonce: 'not-a-uuid'),
        throwsArgumentError,
      );
    });

    test('generates a UUID-formatted filename when no nonce is supplied', () {
      final key = bannerUploadKey('user-123', 'jpg');

      expect(key, startsWith('banners/user-123/'));
      expect(key, endsWith('.jpg'));
      expect(isBannerUploadKeyValid(key, 'user-123'), isTrue);
    });

    test('maps supported image content types to extensions', () {
      expect(extensionForContentType('image/jpeg'), 'jpg');
      expect(extensionForContentType('image/png; charset=binary'), 'png');
      expect(extensionForContentType('image/webp'), 'webp');
      expect(extensionForContentType('application/pdf'), isNull);
    });

    test('extracts a storage key from a public URL without query parameters', () {
      expect(
        bannerKeyFromUrl(
          'https://cdn.example.test/media/banners/user-1/abc.png?signature=secret',
        ),
        'banners/user-1/abc.png',
      );
      expect(bannerKeyFromUrl('not a url'), isNull);
    });
  });

  group('Role contracts', () {
    test('uses the exact contract role strings', () {
      expect(allUserRoles, equals(<String>{
        'student',
        'provider',
        'super_admin',
        'platform_admin',
        'university_admin',
        'operations_manager',
        'finance_manager',
        'content_moderator',
        'customer_support_agent',
        'orders_admin',
      }));
    });

    test('only super admins can assign admin roles', () {
      expect(canAssignRole(roleSuperAdmin, rolePlatformAdmin), isTrue);
      expect(canAssignRole(roleSuperAdmin, roleContentModerator), isTrue);
      expect(canAssignRole(rolePlatformAdmin, roleSuperAdmin), isFalse);
      expect(canAssignRole(rolePlatformAdmin, roleContentModerator), isFalse);
      expect(canAssignRole(rolePlatformAdmin, roleStudent), isTrue);
      expect(canAssignRole(roleUniversityAdmin, roleProvider), isTrue);
      expect(canAssignRole(roleStudent, roleProvider), isFalse);
      expect(canAssignRole(null, roleStudent), isFalse);
    });

    test('navigation exposes new pages only to allowed roles', () {
      final moderatorNav = navigationFor(roleContentModerator).map((item) => item.path).toList();
      expect(moderatorNav, contains('/banners'));
      expect(moderatorNav, contains('/announcements'));
      expect(moderatorNav, contains('/listings'));
      expect(moderatorNav, contains('/moderation'));
      expect(moderatorNav, isNot(contains('/settings')));
      expect(moderatorNav, isNot(contains('/roles')));

      final superNav = navigationFor(roleSuperAdmin).map((item) => item.path).toList();
      expect(superNav, contains('/settings'));
      expect(superNav, contains('/roles'));

      expect(canAccessRoute(roleStudent, '/overview'), isFalse);
      expect(canAccessRoute(rolePlatformAdmin, '/settings'), isTrue);
    });
  });

  group('Admin page helpers', () {
    test('banner targeting treats an empty universityIds list as global', () {
      final global = BannerItem(
        id: 'global',
        title: 'Global',
        imageUrl: 'https://cdn.example.test/global.png',
      );
      final scoped = BannerItem(
        id: 'scoped',
        title: 'Campus only',
        imageUrl: 'https://cdn.example.test/scoped.png',
        universityIds: const <String>['uni-a'],
      );

      expect(global.visibleTo(null), isTrue);
      expect(global.visibleTo('uni-b'), isTrue);
      expect(scoped.visibleTo('uni-a'), isTrue);
      expect(scoped.visibleTo('uni-b'), isFalse);
      expect(scoped.visibleTo(null), isFalse);
    });

    test('filterAdminDocuments applies university, status and search filters', () {
      final docs = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'global',
          'title': 'Welcome',
          'status': 'active',
          'universityIds': <dynamic>[],
        },
        <String, dynamic>{
          'id': 'scoped',
          'title': 'Exam week',
          'status': 'inactive',
          'universityIds': <dynamic>['uni-a'],
        },
      ];

      final scoped = filterAdminDocuments(
        documents: docs,
        universityId: 'uni-a',
        query: 'exam',
        searchKeys: const <String>['title'],
      );
      expect(scoped.map((doc) => doc['id']), equals(<dynamic>['scoped']));

      final globalOnly = filterAdminDocuments(
        documents: docs,
        universityId: 'uni-b',
        status: 'active',
      );
      expect(globalOnly.map((doc) => doc['id']), equals(<dynamic>['global']));

      final approvedListings = filterAdminDocuments(
        documents: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'approved',
            'approvalStatus': 'approved',
            'status': 'active',
          },
          <String, dynamic>{
            'id': 'pending',
            'approvalStatus': 'pending',
            'status': 'active',
          },
        ],
        approvalStatus: 'approved',
      );
      expect(approvedListings.map((doc) => doc['id']), equals(<dynamic>['approved']));
    });

    test('default config keys cover all Worker config sections', () {
      expect(
        AdminApi.defaultConfigKeys,
        containsAll(<String>['app', 'login', 'dashboard', 'university', 'system', 'features']),
      );
    });

    test('config fields preserve their original types', () {
      final strings = configFieldStrings(<String, dynamic>{
        'enabled': true,
        'limit': 5,
        'tags': <dynamic>['a', 'b'],
      });

      expect(strings['tags'], '["a","b"]');
      expect(parseConfigField('false', original: true), isFalse);
      expect(parseConfigField('not-a-number', original: 5), 5);
      expect(parseConfigField('["x"]', original: const <dynamic>['a']), equals(<dynamic>['x']));
      expect(parseConfigField('hello', original: 'old'), 'hello');
    });

    test('stripSecrets removes credentials from persisted payloads', () {
      final cleaned = stripSecrets(<String, dynamic>{
        'email': 'provider@example.test',
        'temporaryPassword': 'must-not-persist',
        'role': 'provider',
      });

      expect(cleaned.containsKey('temporaryPassword'), isFalse);
      expect(cleaned['email'], 'provider@example.test');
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
