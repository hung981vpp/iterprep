import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../profile_providers.dart';

final brightnessProvider = NotifierProvider<BrightnessController, Brightness>(
  BrightnessController.new,
);

class BrightnessController extends Notifier<Brightness> {
  @override
  Brightness build() => ref.watch(appearanceRepositoryProvider).isDark
      ? Brightness.dark
      : Brightness.light;

  Future<void> setDark(bool value) async {
    await ref.read(appearanceRepositoryProvider).setDark(value);
    if (ref.mounted) state = value ? Brightness.dark : Brightness.light;
  }
}
