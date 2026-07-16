import 'dart:async';

import 'models.dart';

class TelemetryService {
  TelemetryService._internal();

  static final TelemetryService instance = TelemetryService._internal();

  final _controller = StreamController<TelemetrySnapshot>.broadcast();
  Stream<TelemetrySnapshot> get updates => _controller.stream;
}
