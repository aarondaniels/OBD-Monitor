import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

enum ObdConnectionStatus { disconnected, scanning, connecting, connected, error }

class DiagnosticRequestDefinition {
  const DiagnosticRequestDefinition({
    required this.parameter,
    required this.command,
    required this.numericParser,
  });

  final TelemetryParameter parameter;
  final String command;
  final double? Function(String response) numericParser;
}

class ObdDevice {
  final String name;
  final String address;
  final bool isWifi;
  final int? port;

  ObdDevice({
    required this.name,
    required this.address,
    this.isWifi = false,
    this.port,
  });

  String get displayName => isWifi ? '$name ($address:${port ?? 23})' : '$name ($address)';
}

class ObdService {
  static const _prefConnectionType = 'obd_connection_type';
  static const _prefBluetoothAddress = 'obd_bluetooth_address';
  static const _prefWifiHost = 'obd_wifi_host';
  static const _prefWifiPort = 'obd_wifi_port';

  ObdService._internal() {
    _statusController.add(_status);
    _restoreSavedConnection();
  }

  static final ObdService instance = ObdService._internal();

  final _statusController = StreamController<ObdConnectionStatus>.broadcast();
  final _snapshotController = StreamController<TelemetrySnapshot>.broadcast();

  ObdConnectionStatus _status = ObdConnectionStatus.disconnected;
  String? lastError;
  ObdDevice? currentDevice;

  BluetoothConnection? _btConnection;
  Socket? _wifiSocket;
  StreamSubscription<Uint8List>? _rawInputSubscription;
  Timer? _pollTimer;

  final Map<TelemetryParameter, TelemetryReading> _realReadings = {};
  final Set<TelemetryParameter> _availableParameters = <TelemetryParameter>{};
  List<ObdDevice> availableDevices = [];

  Stream<ObdConnectionStatus> get statusStream => _statusController.stream;
  Stream<TelemetrySnapshot> get updates => _snapshotController.stream;
  bool get isConnected => _status == ObdConnectionStatus.connected;
  List<TelemetryParameter> get probeableParameters => _requestDefinitions.map((definition) => definition.parameter).toList(growable: false);
  List<TelemetryParameter> get availableParameters => _availableParameters.toList(growable: false);

  int _consecutiveFailures = 0;
  static const int _maxConsecutiveFailures = 5;

  List<DiagnosticRequestDefinition> get _requestDefinitions => <DiagnosticRequestDefinition>[
    DiagnosticRequestDefinition(
      parameter: TelemetryParameter.speed,
      command: '010D',
      numericParser: _parseSpeed,
    ),
    DiagnosticRequestDefinition(
      parameter: TelemetryParameter.rpm,
      command: '010C',
      numericParser: _parseRpm,
    ),
    DiagnosticRequestDefinition(
      parameter: TelemetryParameter.coolantTemp,
      command: '0105',
      numericParser: _parseCoolantTemp,
    ),
    DiagnosticRequestDefinition(
      parameter: TelemetryParameter.batteryVoltage,
      command: '0142',
      numericParser: _parseBatteryVoltage,
    ),
    DiagnosticRequestDefinition(
      parameter: TelemetryParameter.oilTemp,
      command: '015C',
      numericParser: _parseOilTemp,
    ),
  ];

  Future<void> scanBluetoothDevices() async {
    _setStatus(ObdConnectionStatus.scanning);
    availableDevices = [];
    try {
      final granted = await _requestBluetoothPermissions();
      if (!granted) {
        lastError = 'Bluetooth permissions are required to scan for adapters.';
        _setStatus(ObdConnectionStatus.error);
        return;
      }

      final bondedDevices = await FlutterBluetoothSerial.instance.getBondedDevices();
      availableDevices = bondedDevices
          .where((device) => device.name != null)
          .map((device) => ObdDevice(name: device.name ?? 'OBD adapter', address: device.address))
          .toList();
    } catch (error) {
      lastError = error.toString();
      _setStatus(ObdConnectionStatus.error);
      return;
    }
    _setStatus(ObdConnectionStatus.disconnected);
  }

  Future<void> connectBluetooth(String address) async {
    _setStatus(ObdConnectionStatus.connecting);
    try {
      await disconnect();
      final granted = await _requestBluetoothPermissions();
      if (!granted) {
        lastError = 'Bluetooth permissions are required to connect to adapter.';
        _setStatus(ObdConnectionStatus.error);
        return;
      }

      _btConnection = await BluetoothConnection.toAddress(address);
      currentDevice = ObdDevice(name: 'Bluetooth adapter', address: address);
      await _initializeObdConnection();
      await _saveLastBluetoothAddress(address);
      _consecutiveFailures = 0;
      _setStatus(ObdConnectionStatus.connected);
      unawaited(_startPolling());
    } catch (error) {
      lastError = error.toString();
      await disconnect();
      _setStatus(ObdConnectionStatus.error);
    }
  }

  Future<void> connectWifi(String host, int port) async {
    _setStatus(ObdConnectionStatus.connecting);
    try {
      await disconnect();
      _wifiSocket = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
      currentDevice = ObdDevice(
        name: 'Wi-Fi adapter',
        address: host,
        isWifi: true,
        port: port,
      );
      await _initializeObdConnection();
      await _saveLastWifi(host, port);
      _consecutiveFailures = 0;
      _setStatus(ObdConnectionStatus.connected);
      unawaited(_startPolling());
    } catch (error) {
      lastError = error.toString();
      await disconnect();
      _setStatus(ObdConnectionStatus.error);
    }
  }

  Future<void> disconnect() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    await _rawInputSubscription?.cancel();
    _rawInputSubscription = null;
    try {
      await _btConnection?.close();
    } catch (_) {}
    try {
      await _wifiSocket?.close();
    } catch (_) {}
    _btConnection = null;
    _wifiSocket = null;
    currentDevice = null;
    _availableParameters.clear();
    _realReadings.clear();
    _consecutiveFailures = 0;
    _snapshotController.add(TelemetrySnapshot(readings: <TelemetryReading>[], abnormalities: <Abnormality>[]));
    lastError = null;
    _setStatus(ObdConnectionStatus.disconnected);
  }

  Future<void> _saveLastBluetoothAddress(String address) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefConnectionType, 'bluetooth');
    await prefs.setString(_prefBluetoothAddress, address);
    await prefs.remove(_prefWifiHost);
    await prefs.remove(_prefWifiPort);
  }

  Future<void> _saveLastWifi(String host, int port) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefConnectionType, 'wifi');
    await prefs.setString(_prefWifiHost, host);
    await prefs.setInt(_prefWifiPort, port);
    await prefs.remove(_prefBluetoothAddress);
  }

  Future<void> _restoreSavedConnection() async {
    final prefs = await SharedPreferences.getInstance();
    final connectionType = prefs.getString(_prefConnectionType);
    if (connectionType == 'bluetooth') {
      final address = prefs.getString(_prefBluetoothAddress);
      if (address != null) {
        try {
          await connectBluetooth(address);
        } catch (_) {
          _setStatus(ObdConnectionStatus.disconnected);
        }
      }
    } else if (connectionType == 'wifi') {
      final host = prefs.getString(_prefWifiHost);
      final port = prefs.getInt(_prefWifiPort);
      if (host != null && port != null) {
        try {
          await connectWifi(host, port);
        } catch (_) {
          _setStatus(ObdConnectionStatus.disconnected);
        }
      }
    }
  }

  Future<bool> _requestBluetoothPermissions() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return true;
    }

    final scanStatus = await Permission.bluetoothScan.request();
    final connectStatus = await Permission.bluetoothConnect.request();
    final locationStatus = await Permission.locationWhenInUse.request();
    return scanStatus.isGranted && connectStatus.isGranted && locationStatus.isGranted;
  }

  Future<void> _initializeObdConnection() async {
    final initCommands = <String>['ATZ', 'ATE0', 'ATH0', 'ATL0', 'ATS0', 'ATSP0'];
    for (final command in initCommands) {
      try {
        await _writeRawCommand(command);
        await Future<void>.delayed(const Duration(milliseconds: 150));
      } catch (_) {
        rethrow;
      }
    }
  }

  Future<void> _startPolling() async {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!isConnected) return;
      await _pollSupportedParameters();
    });
    await _discoverAvailableParameters();
    await _pollSupportedParameters();
  }

  Future<void> _discoverAvailableParameters() async {
    if (!isConnected) return;
    _availableParameters.clear();

    for (final request in _requestDefinitions) {
      final reading = await _fetchReading(request);
      if (reading != null) {
        _realReadings[request.parameter] = reading;
        _availableParameters.add(request.parameter);
      }
    }

    if (_availableParameters.isEmpty) {
      lastError = 'No supported OBD values were detected from the adapter.';
    } else {
      lastError = null;
    }

    _emitRealSnapshot();
  }

  Future<void> _pollSupportedParameters() async {
    if (!isConnected) return;

    final requestsToPoll = _availableParameters.isEmpty
        ? _requestDefinitions
        : _requestDefinitions.where((request) => _availableParameters.contains(request.parameter)).toList(growable: false);

    var updatedAny = false;
    for (final request in requestsToPoll) {
      final reading = await _fetchReading(request);
      if (reading != null) {
        _realReadings[request.parameter] = reading;
        _availableParameters.add(request.parameter);
        updatedAny = true;
      }
    }

    if (updatedAny) {
      _consecutiveFailures = 0;
      lastError = null;
    } else {
      _consecutiveFailures += 1;
      if (_consecutiveFailures >= _maxConsecutiveFailures) {
        lastError = 'The adapter stopped returning usable OBD responses.';
      }
    }

    _emitRealSnapshot();
  }

  Future<TelemetryReading?> _fetchReading(DiagnosticRequestDefinition request) async {
    try {
      final response = await _sendCommand(request.command);
      if (response == null) return null;
      final cleaned = response.replaceAll(RegExp(r'[\s\r\n>]+'), '').toUpperCase();
      if (cleaned.isEmpty) return null;

      final numericValue = request.numericParser(cleaned);
      if (numericValue == null) return null;
      return TelemetryReading(parameter: request.parameter, value: numericValue);
    } catch (_) {
      return null;
    }
  }

  double? _parseSpeed(String response) {
    if (!response.contains('410D')) return null;
    final match = RegExp(r'410D([0-9A-F]{2})').firstMatch(response);
    if (match == null) return null;
    return int.parse(match.group(1)!, radix: 16).toDouble();
  }

  double? _parseRpm(String response) {
    if (!response.contains('410C')) return null;
    final match = RegExp(r'410C([0-9A-F]{2})([0-9A-F]{2})').firstMatch(response);
    if (match == null) return null;
    final a = int.parse(match.group(1)!, radix: 16);
    final b = int.parse(match.group(2)!, radix: 16);
    return ((a * 256) + b) / 4.0;
  }

  double? _parseCoolantTemp(String response) {
    if (!response.contains('4105')) return null;
    final match = RegExp(r'4105([0-9A-F]{2})').firstMatch(response);
    if (match == null) return null;
    final value = int.parse(match.group(1)!, radix: 16);
    return (value - 40) * 9 / 5 + 32;
  }

  double? _parseBatteryVoltage(String response) {
    if (!response.contains('4142')) return null;
    final match = RegExp(r'4142([0-9A-F]{2})').firstMatch(response);
    if (match == null) return null;
    final value = int.parse(match.group(1)!, radix: 16);
    return value / 10.0;
  }

  double? _parseOilTemp(String response) {
    if (!response.contains('415C')) return null;
    final match = RegExp(r'415C([0-9A-F]{2})').firstMatch(response);
    if (match == null) return null;
    final value = int.parse(match.group(1)!, radix: 16);
    return (value - 40) * 9 / 5 + 32;
  }


  Future<String?> _sendCommand(String command) async {
    if (_btConnection == null && _wifiSocket == null) return null;
    await _writeRawCommand(command);
    return await _readRawResponse();
  }

  Future<void> _writeRawCommand(String command) async {
    final payload = utf8.encode('$command\r');
    if (_btConnection != null) {
      _btConnection!.output.add(payload);
      await _btConnection!.output.allSent;
    } else if (_wifiSocket != null) {
      _wifiSocket!.add(payload);
      await _wifiSocket!.flush();
    }
  }

  Future<String?> _readRawResponse() async {
    final buffer = StringBuffer();
    final completer = Completer<String>();
    StreamSubscription<Uint8List>? subscription;

    void handleData(Uint8List data) {
      buffer.write(utf8.decode(data, allowMalformed: true));
      if (buffer.toString().contains('>')) {
        subscription?.cancel();
        if (!completer.isCompleted) {
          completer.complete(buffer.toString());
        }
      }
    }

    if (_btConnection != null) {
      subscription = _btConnection!.input!.listen(handleData,
          onError: (error) {
            subscription?.cancel();
            if (!completer.isCompleted) completer.completeError(error);
          },
          onDone: () {
            if (!completer.isCompleted) completer.complete(buffer.toString());
          });
    } else if (_wifiSocket != null) {
      subscription = _wifiSocket!.listen(handleData,
          onError: (error) {
            subscription?.cancel();
            if (!completer.isCompleted) completer.completeError(error);
          },
          onDone: () {
            if (!completer.isCompleted) completer.complete(buffer.toString());
          });
    }

    return completer.future.timeout(const Duration(seconds: 3), onTimeout: () {
      subscription?.cancel();
      return buffer.toString();
    });
  }

  void _emitRealSnapshot() {
    final readings = telemetryDefinitions
        .where((definition) => _realReadings.containsKey(definition.parameter))
        .map((definition) => _realReadings[definition.parameter]!)
        .toList();
    final abnormalities = readings
        .where((reading) => reading.isAbnormal)
        .map((reading) {
          final definition = reading.definition;
          final message = reading.value < definition.minNominal
              ? '${definition.label} is below nominal (${definition.formatValue(definition.minNominal)} ${definition.unit})'
              : '${definition.label} is above nominal (${definition.formatValue(definition.maxNominal)} ${definition.unit})';
          return Abnormality(reading: reading, message: message);
        })
        .toList();
    _snapshotController.add(TelemetrySnapshot(readings: readings, abnormalities: abnormalities));
  }

  void _setStatus(ObdConnectionStatus nextStatus) {
    _status = nextStatus;
    _statusController.add(_status);
  }
}
