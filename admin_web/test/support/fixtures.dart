import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_ui/shadcn.dart' show ShadToast, ShadIconButton;
import 'package:iterprep_admin/app/app.dart';
import 'package:iterprep_admin/core/network/admin_api.dart';
import 'package:iterprep_admin/features/auth/auth_providers.dart';
import 'package:iterprep_admin/features/auth/domain/admin_auth.dart';

Future<void> dismissAdminToast(WidgetTester tester) async {
  final close = find.descendant(
    of: find.byType(ShadToast),
    matching: find.byType(ShadIconButton),
  );
  expect(close, findsOneWidget);
  await tester.tap(close);
  await tester.pumpAndSettle();
  expect(find.byType(ShadToast), findsNothing);
}

class FakeAuth implements AdminAuth {
  AdminSession session = const AdminSession();
  final events = StreamController<AdminSession>.broadcast();
  final logins = <LoginProvider>[];
  String? token = 'fixture-access';
  @override
  String? get unavailableReason => null;
  @override
  AdminSession get current => session;
  void login([String id = 'user-1']) {
    session = AdminSession(userId: id, email: 'fixture@example.test');
    events.add(session);
  }

  @override
  Stream<AdminSession> watch() => Stream.multi((controller) {
    final sub = events.stream.listen(controller.add);
    controller.add(session);
    controller.onCancel = sub.cancel;
  });
  @override
  Future<String?> accessToken() async => token;
  @override
  Future<void> signIn(LoginProvider provider) async {
    logins.add(provider);
  }

  @override
  Future<void> signOut() async {
    session = const AdminSession();
    events.add(session);
  }

  Future<void> close() => events.close();
}

class Adapter implements HttpClientAdapter {
  Adapter(this.respond);
  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(Object? data, {int status = 200}) =>
    ResponseBody.fromString(
      data == null ? '' : jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, dynamic> frameJson({
  String id = 'frame-1',
  int revision = 1,
  String status = 'DRAFT',
}) => {
  'id': id,
  'career_role_id': 'role-1',
  'role': 'Backend Developer',
  'level': 'INTERN',
  'technology': 'python',
  'technology_name': 'Python',
  'version': 1,
  'revision': revision,
  'status': status,
  'approved_by': status == 'DRAFT' ? null : 'user-1',
  'approval_note': status == 'DRAFT' ? null : 'fixture-only',
  'published_at': status == 'DRAFT' ? null : '2026-12-09T00:00:00Z',
  'skills': [
    {
      'id': 'skill-1',
      'name': 'SQL',
      'weight': 1,
      'target_theta': 0,
      'is_required': true,
    },
  ],
};

class FixtureApi {
  List<String> roles = ['expert'];
  final technologies = <Map<String, dynamic>>[
    {'code': 'python', 'name': 'Python', 'is_active': true},
  ];
  final skills = <Map<String, dynamic>>[
    {
      'id': 'skill-1',
      'code': 'sql',
      'name': 'SQL',
      'description': null,
      'misconceptions': <String>[],
      'is_active': true,
    },
  ];
  final frames = <Map<String, dynamic>>[frameJson()];
  bool conflict = false;
  int? contentStatus;
  Completer<void>? pendingWrite;
  ResponseBody page(List<Map<String, dynamic>> items) =>
      jsonResponse({'items': items, 'next_cursor': null});
  Future<ResponseBody> respond(RequestOptions r) async {
    final path = r.uri.path.replaceFirst('/v1/', '');
    final body = r.data is Map
        ? Map<String, dynamic>.from(r.data as Map)
        : <String, dynamic>{};
    if (path == 'me') {
      return jsonResponse({
        'id': 'user-1',
        'display_name': 'Chuyên gia thử nghiệm',
        'roles': roles,
      });
    }
    if (contentStatus != null) {
      return jsonResponse({
        'detail': {
          'code': 'content_forbidden',
          'message': 'private diagnostic',
        },
      }, status: contentStatus!);
    }
    if (r.method != 'GET' && pendingWrite != null) await pendingWrite!.future;
    if (r.method != 'GET' && conflict) {
      return jsonResponse({
        'detail': {'code': 'revision_conflict'},
      }, status: 409);
    }
    if (path.endsWith('/roles')) {
      return jsonResponse([
        {'id': 'role-1', 'name': 'Backend Developer', 'is_active': true},
      ]);
    }
    for (final catalog in ['technologies', 'skills']) {
      final list = catalog == 'skills' ? skills : technologies;
      if (path == 'admin/content/$catalog') {
        if (r.method == 'GET') return page(list);
        final created = <String, dynamic>{
          ...body,
          'is_active': true,
          if (catalog == 'skills') 'id': 'skill-${list.length + 1}',
        };
        list.add(created);
        return jsonResponse(created, status: 201);
      }
      if (path.startsWith('admin/content/$catalog/')) {
        final item = list.firstWhere(
          (i) => (i['id'] ?? i['code']) == path.split('/').last,
        );
        item.addAll(body);
        return jsonResponse(item);
      }
    }
    if (path == 'admin/content/frameworks') {
      if (r.method == 'GET') return page(frames);
      final created = frameJson(id: 'frame-${frames.length + 1}');
      created['skills'] = [
        for (final s in body['skills'] as List)
          {
            'id': s['skill_id'],
            'name': 'SQL',
            'weight': s['weight'],
            'target_theta': s['target_theta'],
            'is_required': s['is_required'],
          },
      ];
      frames.add(created);
      return jsonResponse(created, status: 201);
    }
    final parts = path.split('/');
    if (parts.length >= 4 && parts[2] == 'frameworks') {
      final frame = frames.firstWhere((f) => f['id'] == parts[3]);
      if (parts.length == 4) {
        if (r.method == 'DELETE') {
          frames.remove(frame);
          return jsonResponse(null, status: 204);
        }
        return jsonResponse(frame);
      }
      switch (parts.last) {
        case 'publication-check':
          return jsonResponse({
            'revision': frame['revision'],
            'ready': true,
            'issues': [],
          });
        case 'skills':
          frame['revision'] = (frame['revision'] as int) + 1;
          frame['skills'] = [
            for (final s in body['skills'] as List)
              {
                'id': s['skill_id'],
                'name': 'SQL',
                'weight': s['weight'],
                'target_theta': s['target_theta'],
                'is_required': s['is_required'],
              },
          ];
        case 'publish':
          frame['status'] = 'PUBLISHED';
          frame['revision'] = (frame['revision'] as int) + 1;
          frame['approval_note'] = body['approval_note'];
        case 'retire':
          frame['status'] = 'RETIRED';
        case 'clone':
          final copied = frameJson(id: 'frame-${frames.length + 1}');
          frames.add(copied);
          return jsonResponse(copied, status: 201);
      }
      return jsonResponse(frame);
    }
    return jsonResponse({
      'detail': {'code': 'not_found'},
    }, status: 404);
  }
}

Future<ProviderContainer> mountAdmin(
  WidgetTester tester, {
  required FakeAuth auth,
  required Adapter adapter,
  Key? captureKey,
}) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
    ..httpClientAdapter = adapter;
  final container = ProviderContainer(
    overrides: [
      adminAuthProvider.overrideWithValue(auth),
      adminApiProvider.overrideWith(
        (ref) => AdminApi(
          dio,
          auth,
          ref.watch(adminUserIdProvider),
          onDenied: (e) {
            if (ref.mounted) ref.read(accessBlockProvider.notifier).block(e);
          },
        ),
      ),
    ],
  );
  addTearDown(() async {
    container.dispose();
    dio.close();
    await auth.close();
  });
  await tester.pumpWidget(
    RepaintBoundary(
      key: captureKey,
      child: UncontrolledProviderScope(
        container: container,
        child: const AdminApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}
