// Debug-only synthetic acceptance entrypoint, never imported by lib/main.dart.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iterprep/app/app.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_account.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';

import '../support/fake_auth_repository.dart';

Future<void> main() async {
  if (!kDebugMode) throw StateError('Synthetic acceptance is debug-only');
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('FIXTURE_API_URL');
  const user = String.fromEnvironment('FIXTURE_USER_ID');
  const token = String.fromEnvironment('FIXTURE_TOKEN');
  if (url != 'http://127.0.0.1:8018/v1/' ||
      user.isEmpty ||
      token != 'SYNTHETIC-M3-$user') {
    throw StateError('Requires the isolated loopback fixture configuration');
  }
  final auth = FakeAuthRepository()..token = token;
  auth.emit(
    const AuthSnapshot(
      account: AuthAccount(id: user, displayName: 'SYNTHETIC ONLY'),
    ),
  );
  final preferences = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      apiClientProvider.overrideWithValue(
        ApiClient(
          Dio(
            BaseOptions(
              baseUrl: url,
              receiveTimeout: const Duration(seconds: 30),
            ),
          ),
          auth,
          user,
        ),
      ),
      preferencesProvider.overrideWithValue(preferences),
    ],
  );
  container.read(routerProvider).go('/learning');
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            ColoredBox(
              color: Color(0xFF754000),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.all(6),
                  child: Text(
                    'SYNTHETIC • AI giả lập • Không phải đo năng lực thật',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      color: Color(0xFFFFFFFF),
                      fontSize: 12,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
            Expanded(child: IterPrepApp()),
          ],
        ),
      ),
    ),
  );
}
