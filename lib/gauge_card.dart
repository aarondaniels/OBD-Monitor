import 'package:flutter/material.dart';

import 'models.dart';

class GaugeCard extends StatelessWidget {
  const GaugeCard({super.key, required this.reading, required this.definition});

  final TelemetryReading reading;
  final TelemetryDefinition definition;

  @override
  Widget build(BuildContext context) {
    final abnormal = reading.isAbnormal;
    final color = abnormal
        ? Colors.redAccent
        : Theme.of(context).colorScheme.primary;
    final progress = _calculateProgress();

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              definition.label,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  reading.displayValue,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  definition.unit,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: progress,
              color: color,
              backgroundColor: Colors.grey.shade200,
            ),
            const SizedBox(height: 8),
            if (abnormal)
              Text(
                'Abnormal',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: Colors.redAccent),
              ),
          ],
        ),
      ),
    );
  }

  double _calculateProgress() {
    final nominalMin = definition.minNominal;
    final nominalMax = definition.maxNominal;
    final value = reading.value;
    if (value <= nominalMin) return 0.0;
    if (value >= nominalMax) return 1.0;
    return (value - nominalMin) / (nominalMax - nominalMin);
  }
}
