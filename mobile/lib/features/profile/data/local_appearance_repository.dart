import 'package:shared_preferences/shared_preferences.dart';

import '../domain/appearance_repository.dart';

class LocalAppearanceRepository implements AppearanceRepository {
  const LocalAppearanceRepository(this.preferences);
  final SharedPreferences preferences;

  @override
  bool get isDark => preferences.getBool('dark') == true;

  @override
  Future<void> setDark(bool value) async {
    if (!await preferences.setBool('dark', value)) {
      throw StateError('Không lưu được giao diện.');
    }
  }
}
