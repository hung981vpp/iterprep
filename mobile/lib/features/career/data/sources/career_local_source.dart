import 'package:shared_preferences/shared_preferences.dart';

class CareerLocalSource {
  const CareerLocalSource(this.preferences);
  final SharedPreferences preferences;
  static const goalKey = 'goal.v1';

  String? readGoal() => preferences.getString(goalKey);
  Future<void> writeGoal(String value) async {
    if (!await preferences.setString(goalKey, value)) {
      throw StateError('Không lưu được mục tiêu. Vui lòng thử lại.');
    }
  }
}
