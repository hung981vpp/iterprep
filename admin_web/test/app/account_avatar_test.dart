import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/shared/widgets/admin_avatar.dart';

import '../support/fixtures.dart';

const photo = 'https://lh3.googleusercontent.com/a/SYNTHETIC=s96-c';

void main() {
  test('Only bounded Google HTTPS avatar URLs reach the image widget', () {
    expect(googleAvatarUrl(photo), photo);
    for (final value in <String?>[
      null,
      '',
      'data:image/png;base64,abc',
      '/image.png',
      'http://lh3.googleusercontent.com/a/photo',
      'https://lh3.googleusercontent.com.evil.test/a/photo',
      'https://user@lh3.googleusercontent.com/a/photo',
      'https://lh3.googleusercontent.com:444/a/photo',
      'https://lh3.googleusercontent.com/',
      'https://lh3.googleusercontent.com/a/photo#fragment',
      'https://lh3.googleusercontent.com/a/has space',
      'https://lh3.googleusercontent.com/a/${'x' * 2048}',
    ]) {
      expect(googleAvatarUrl(value), isNull, reason: value);
    }
  });

  testWidgets(
    'Google photo reaches topbar; account change clears previous photo',
    (tester) async {
      final auth = FakeAuth()..login();
      final fixture = FixtureApi();
      final adapter = Adapter((r) {
        if (r.path == 'me') {
          return jsonResponse({
            'id': auth.current.userId,
            'display_name': 'Synthetic account',
            'roles': ['admin'],
            'avatar_url': auth.current.userId == 'user-1' ? photo : null,
          });
        }
        return fixture.respond(r);
      });
      await mountAdmin(tester, auth: auth, adapter: adapter);
      expect(tester.widget<KiteAvatar>(find.byType(KiteAvatar)).src, photo);
      // Widget tests return an offline HTTP400 for network images: initials remain.
      await tester.pumpAndSettle();
      expect(find.text('SA'), findsOneWidget);
      expect(tester.takeException(), isNull);
      auth.login('user-2');
      await tester.pumpAndSettle();
      expect(tester.widget<KiteAvatar>(find.byType(KiteAvatar)).src, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [375.0, 1440.0]) {
    testWidgets('Account avatars keep exact identities at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = FixtureApi()..roles = ['admin'];
      final adapter = Adapter((r) {
        if (r.path == 'admin/console/accounts') {
          return jsonResponse({
            'items': [
              {
                'id': 'person-a',
                'display_name': 'Same Name',
                'roles': ['learner'],
                'account_status': 'ACTIVE',
                'avatar_url': photo,
              },
              {
                'id': 'person-b',
                'display_name': 'Same Name',
                'roles': ['learner'],
                'account_status': 'ACTIVE',
                'avatar_url': null,
              },
            ],
            'next_cursor': null,
          });
        }
        return fixture.respond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/accounts');
      await tester.pumpAndSettle();
      for (final (id, url) in [('person-a', photo), ('person-b', null)]) {
        final avatar = find.byWidgetPredicate(
          (w) => w is AdminAvatar && w.id == id,
        );
        expect(avatar, findsOneWidget);
        expect(
          tester
              .widget<KiteAvatar>(
                find.descendant(of: avatar, matching: find.byType(KiteAvatar)),
              )
              .src,
          url,
        );
      }
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      expect(find.textContaining('googleusercontent'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
