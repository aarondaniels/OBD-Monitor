import 'package:flutter/material.dart';

import 'dashboard_screen.dart';

void main() {
  runApp(const VehicleMonitoringApp());
}

class VehicleMonitoringApp extends StatelessWidget {
  const VehicleMonitoringApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vehicle Monitoring',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: const DashboardScreen(),
    );
  }
}
