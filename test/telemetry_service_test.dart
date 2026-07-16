import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_monitoring/models.dart';
import 'package:vehicle_monitoring/obd_service.dart';
import 'package:vehicle_monitoring/telemetry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('TelemetryService does not emit simulated updates', () async {
    final service = TelemetryService.instance;
    final snapshots = <TelemetrySnapshot>[];
    final subscription = service.updates.listen(snapshots.add);

    await Future<void>.delayed(const Duration(milliseconds: 1200));

    await subscription.cancel();

    expect(snapshots, isEmpty);
  });

  test('ObdService exposes probeable parameters', () {
    final service = ObdService.instance;

    final probeable = service.probeableParameters;

    expect(probeable, contains(TelemetryParameter.speed));
    expect(probeable, contains(TelemetryParameter.rpm));
    expect(probeable, contains(TelemetryParameter.coolantTemp));
    expect(probeable, contains(TelemetryParameter.batteryVoltage));
    expect(probeable, contains(TelemetryParameter.oilTemp));
  });
}
