import 'package:flutter_driver/driver_extension.dart';

import 'main.dart' as app;

/// Entrypoint for driving the app with Flutter Driver:
///   flutter run -t lib/driver_main.dart --dart-define-from-file=secrets.json
void main() {
  enableFlutterDriverExtension();
  app.main();
}
