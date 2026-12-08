import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/preferences.dart';

final brightnessProvider = NotifierProvider<BrightnessController, Brightness>(
  BrightnessController.new,
);

class BrightnessController extends Notifier<Brightness> {
  @override
  Brightness build() => ref.read(preferencesProvider).getBool('dark') == true
      ? Brightness.dark
      : Brightness.light;
  Future<void> setDark(bool value) async {
    if (!await ref.read(preferencesProvider).setBool('dark', value)) {
      throw StateError('Không lưu được giao diện.');
    }
    state = value ? Brightness.dark : Brightness.light;
  }
}
