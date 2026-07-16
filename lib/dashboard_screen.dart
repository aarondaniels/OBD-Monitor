import 'dart:async';

import 'package:flutter/material.dart';

import 'gauge_card.dart';
import 'models.dart';
import 'obd_service.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _selectedParameters = <TelemetryParameter>{};

  final _obdService = ObdService.instance;
  late StreamSubscription<ObdConnectionStatus> _statusSubscription;
  ObdConnectionStatus _connectionStatus = ObdConnectionStatus.disconnected;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _connectionStatus = _obdService.isConnected ? ObdConnectionStatus.connected : ObdConnectionStatus.disconnected;
    _statusSubscription = _obdService.statusStream.listen((status) {
      setState(() {
        _connectionStatus = status;
      });
    });
  }

  @override
  void dispose() {
    _statusSubscription.cancel();
    super.dispose();
  }

  Future<void> _showParameterSelection() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Select displayed gauges', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              if (_obdService.probeableParameters.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No supported OBD/CAN parameters are available for this connection.'),
                )
              else
                ..._obdService.probeableParameters.map((parameter) {
                  final definition = definitionFor(parameter);
                  final effectiveSelection = _selectedParameters.isEmpty
                      ? _obdService.availableParameters.isEmpty
                          ? _obdService.probeableParameters.toSet()
                          : _obdService.availableParameters.toSet()
                      : _selectedParameters;
                  return CheckboxListTile(
                    value: effectiveSelection.contains(parameter),
                    title: Text(definition.label),
                    subtitle: Text(definition.unit.isEmpty ? 'Discrete value' : definition.unit),
                    onChanged: (checked) {
                      setState(() {
                        final nextSelection = _selectedParameters.isEmpty
                            ? (_obdService.availableParameters.isEmpty
                                ? _obdService.probeableParameters.toSet()
                                : _obdService.availableParameters.toSet())
                            : Set<TelemetryParameter>.from(_selectedParameters);
                        if (checked == true) {
                          nextSelection.add(parameter);
                        } else {
                          nextSelection.remove(parameter);
                        }
                        _selectedParameters
                          ..clear()
                          ..addAll(nextSelection);
                      });
                    },
                  );
                }),
              const SizedBox(height: 16),
              Center(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done'),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  String get _connectionLabel {
    switch (_connectionStatus) {
      case ObdConnectionStatus.connected:
        return 'Adapter connected';
      case ObdConnectionStatus.connecting:
        return 'Connecting...';
      case ObdConnectionStatus.scanning:
        return 'Scanning for adapters';
      case ObdConnectionStatus.error:
        return 'Connection error';
      case ObdConnectionStatus.disconnected:
        return 'No adapter connected';
    }
  }

  IconData get _connectionIcon {
    if (_connectionStatus == ObdConnectionStatus.connected && _obdService.currentDevice?.isWifi == true) {
      return Icons.wifi;
    }
    return _connectionStatus == ObdConnectionStatus.connected ? Icons.bluetooth_connected : Icons.bluetooth_disabled;
  }

  Future<void> _selectAdapter() async {
    setState(() {
      _scanning = true;
    });
    await _obdService.scanBluetoothDevices();
    setState(() {
      _scanning = false;
    });

    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        final devices = _obdService.availableDevices;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: const Text('OBD-II connection options'),
                  trailing: _scanning ? const CircularProgressIndicator() : null,
                ),
                const SizedBox(height: 12),
                if (devices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No paired Bluetooth OBD-II adapters found. Pair the adapter in device settings and try again.'),
                  )
                else
                  ...devices.map((device) {
                    return ListTile(
                      leading: const Icon(Icons.bluetooth),
                      title: Text(device.displayName),
                      onTap: () {
                        final selected = device;
                        Navigator.of(context).pop();
                        if (!mounted) return;
                        _connectAdapter(selected);
                      },
                    );
                  }),
                const SizedBox(height: 12),
                ListTile(
                  leading: const Icon(Icons.wifi),
                  title: const Text('Manual Wi-Fi adapter'),
                  subtitle: const Text('Enter host and port for your OBD-II Wi-Fi adapter'),
                  onTap: () {
                    Navigator.of(context).pop();
                    if (!mounted) return;
                    _showWifiEntryDialog();
                  },
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _connectAdapter(ObdDevice device) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await _obdService.connectBluetooth(device.address);
    if (!mounted) return;
    if (_obdService.isConnected) {
      messenger.showSnackBar(
        SnackBar(content: Text('Connected to ${device.displayName}')),
      );
    } else if (_obdService.lastError != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('Connection failed: ${_obdService.lastError}')),
      );
    }
  }

  Future<void> _connectWifi(String host, int port) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await _obdService.connectWifi(host, port);
    if (!mounted) return;
    if (_obdService.isConnected) {
      messenger.showSnackBar(
        SnackBar(content: Text('Connected to Wi-Fi adapter at $host:$port')),
      );
    } else if (_obdService.lastError != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('Connection failed: ${_obdService.lastError}')),
      );
    }
  }

  Future<void> _disconnectAdapter() async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await _obdService.disconnect();
    if (!mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('OBD-II adapter disconnected')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isConnected = _connectionStatus == ObdConnectionStatus.connected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Vehicle Monitoring'),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: 'Choose gauges',
            onPressed: _showParameterSelection,
          ),
        ],
      ),
      body: StreamBuilder<TelemetrySnapshot>(
        stream: _obdService.updates,
        initialData: TelemetrySnapshot(readings: <TelemetryReading>[], abnormalities: <Abnormality>[]),
        builder: (context, snapshot) {
          final telemetry = snapshot.data ?? TelemetrySnapshot(readings: <TelemetryReading>[], abnormalities: <Abnormality>[]);

          if (telemetry.readings.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.bluetooth_connected, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      isConnected ? 'Waiting for usable OBD-II data…' : 'Connect an OBD-II adapter to see live readings',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isConnected
                          ? (_obdService.lastError ?? 'The adapter is connected, but no supported values have been returned yet.')
                          : 'Once connected, this dashboard will show only actual OBD data.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            );
          }
          final alerts = telemetry.abnormalities;
          final availableParameters = _obdService.availableParameters;
          final effectiveSelectedParameters = _selectedParameters.isEmpty && availableParameters.isNotEmpty
              ? availableParameters.toSet()
              : _selectedParameters;
          final selectedReadings = telemetry.readings
              .where((reading) => effectiveSelectedParameters.contains(reading.parameter))
              .toList();
          final hiddenAbnormalities = alerts.where((abnormality) => !effectiveSelectedParameters.contains(abnormality.reading.parameter)).toList();

          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Card(
                  child: ListTile(
                    leading: Icon(_connectionIcon, color: isConnected ? Colors.greenAccent : null),
                    title: Text(_connectionLabel),
                    subtitle: Text(currentDeviceSubtitle()),
                    trailing: FilledButton(
                      onPressed: isConnected ? _disconnectAdapter : _selectAdapter,
                      child: Text(isConnected ? 'Disconnect' : 'Connect'),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (alerts.isNotEmpty)
                  Card(
                    color: Colors.red.shade700,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.warning, color: Colors.white),
                              const SizedBox(width: 12),
                              Text(
                                'Abnormal values detected',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(color: Colors.white),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ...alerts.take(2).map(
                            (abnormality) => Text(
                              abnormality.message,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                          if (alerts.length > 2)
                            Text(
                              '+${alerts.length - 2} more abnormal values',
                              style: const TextStyle(color: Colors.white70),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Expanded(
                  child: GridView.count(
                    crossAxisCount: MediaQuery.of(context).orientation == Orientation.portrait ? 2 : 3,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    children: selectedReadings
                        .map((reading) => GaugeCard(
                              reading: reading,
                              definition: reading.definition,
                            ))
                        .toList(),
                  ),
                ),
                const SizedBox(height: 16),
                if (hiddenAbnormalities.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Hidden abnormal values', style: Theme.of(context).textTheme.titleMedium),
                  ),
                  const SizedBox(height: 8),
                  Column(
                    children: hiddenAbnormalities
                        .map((abnormality) => ListTile(
                              leading: const Icon(Icons.report_problem, color: Colors.orangeAccent),
                              title: Text(abnormality.reading.definition.label),
                              subtitle: Text(abnormality.message),
                            ))
                        .toList(),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  String currentDeviceSubtitle() {
    if (_connectionStatus == ObdConnectionStatus.connected && _obdService.currentDevice != null) {
      return _obdService.currentDevice!.displayName;
    }
    if (_connectionStatus == ObdConnectionStatus.error && _obdService.lastError != null) {
      return _obdService.lastError!;
    }
    return 'Tap Connect to choose a paired OBD-II adapter or enter manual Wi-Fi settings.';
  }

  Future<void> _showWifiEntryDialog() async {
    final hostController = TextEditingController();
    final portController = TextEditingController(text: '35000');
    final formKey = GlobalKey<FormState>();

    final connect = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Wi-Fi OBD-II adapter'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: hostController,
                  decoration: const InputDecoration(
                    labelText: 'Host',
                    hintText: '192.168.0.10',
                  ),
                  keyboardType: TextInputType.url,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Enter the adapter host';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: portController,
                  decoration: const InputDecoration(
                    labelText: 'Port',
                    hintText: '35000',
                  ),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return 'Enter the adapter port';
                    }
                    final parsed = int.tryParse(text);
                    if (parsed == null || parsed <= 0) {
                      return 'Enter a valid port number';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() == true) {
                  Navigator.of(context).pop(true);
                }
              },
              child: const Text('Connect'),
            ),
          ],
        );
      },
    );

    if (connect != true || !mounted) return;
    final host = hostController.text.trim();
    final port = int.tryParse(portController.text.trim());
    if (port == null) return;
    await _connectWifi(host, port);
  }
}
