import 'package:flutter_test/flutter_test.dart';

import 'learning_loop_app.dart' as fixture;

void main() {
  test(
    'synthetic entrypoint refuses missing loopback fixture configuration',
    () async {
      await expectLater(fixture.main(), throwsStateError);
    },
  );
}
