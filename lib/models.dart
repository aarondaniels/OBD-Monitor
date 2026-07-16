enum TelemetryParameter {
  speed,
  rpm,
  coolantTemp,
  transmissionTemp,
  gear,
  batteryVoltage,
  oilPressure,
  oilTemp,
  tirePressure,
}

class TelemetryDefinition {
  final TelemetryParameter parameter;
  final String label;
  final String unit;
  final double minNominal;
  final double maxNominal;
  final bool integerValue;

  const TelemetryDefinition({
    required this.parameter,
    required this.label,
    required this.unit,
    required this.minNominal,
    required this.maxNominal,
    this.integerValue = false,
  });

  bool isInNominalRange(double value) {
    return value >= minNominal && value <= maxNominal;
  }

  String formatValue(double value) {
    if (integerValue) {
      return value.round().toString();
    }
    return value.toStringAsFixed(1);
  }
}

const telemetryDefinitions = <TelemetryDefinition>[
  TelemetryDefinition(
    parameter: TelemetryParameter.speed,
    label: 'Speed',
    unit: 'mph',
    minNominal: 0,
    maxNominal: 90,
    integerValue: true,
  ),
  TelemetryDefinition(
    parameter: TelemetryParameter.rpm,
    label: 'RPM',
    unit: 'rpm',
    minNominal: 600,
    maxNominal: 6500,
    integerValue: true,
  ),
  TelemetryDefinition(
    parameter: TelemetryParameter.coolantTemp,
    label: 'Coolant Temp',
    unit: '°F',
    minNominal: 175,
    maxNominal: 225,
  ),
  TelemetryDefinition(
    parameter: TelemetryParameter.transmissionTemp,
    label: 'Transmission Temp',
    unit: '°F',
    minNominal: 150,
    maxNominal: 220,
  ),
  TelemetryDefinition(
    parameter: TelemetryParameter.gear,
    label: 'Gear',
    unit: '',
    minNominal: 1,
    maxNominal: 7,
    integerValue: true,
  ),
  TelemetryDefinition(
    parameter: TelemetryParameter.batteryVoltage,
    label: 'Battery Voltage',
    unit: 'V',
    minNominal: 12.2,
    maxNominal: 14.8,
  ),
  TelemetryDefinition(
    parameter: TelemetryParameter.oilPressure,
    label: 'Oil Pressure',
    unit: 'psi',
    minNominal: 20,
    maxNominal: 80,
  ),
  TelemetryDefinition(
    parameter: TelemetryParameter.oilTemp,
    label: 'Oil Temp',
    unit: '°F',
    minNominal: 180,
    maxNominal: 250,
  ),
  TelemetryDefinition(
    parameter: TelemetryParameter.tirePressure,
    label: 'Tire Pressure',
    unit: 'psi',
    minNominal: 30,
    maxNominal: 42,
  ),
];

TelemetryDefinition definitionFor(TelemetryParameter parameter) {
  return telemetryDefinitions.firstWhere(
    (definition) => definition.parameter == parameter,
  );
}

class TelemetryReading {
  final TelemetryParameter parameter;
  final double value;
  final DateTime timestamp;

  TelemetryReading({
    required this.parameter,
    required this.value,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  TelemetryDefinition get definition => definitionFor(parameter);

  bool get isAbnormal => !definition.isInNominalRange(value);

  String get displayValue => definition.formatValue(value);
}

class Abnormality {
  final TelemetryReading reading;
  final String message;

  Abnormality({required this.reading, required this.message});
}

class TelemetrySnapshot {
  final List<TelemetryReading> readings;
  final List<Abnormality> abnormalities;

  TelemetrySnapshot({required this.readings, required this.abnormalities});

  TelemetryReading? readingFor(TelemetryParameter parameter) {
    return readings.firstWhere(
      (reading) => reading.parameter == parameter,
      orElse: () => TelemetryReading(parameter: parameter, value: 0.0),
    );
  }
}
