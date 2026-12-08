abstract interface class AppearanceRepository {
  bool get isDark;
  Future<void> setDark(bool value);
}
