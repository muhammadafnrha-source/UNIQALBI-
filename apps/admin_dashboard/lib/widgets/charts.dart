import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:uniqalbi_design_system/design_system.dart';

class AdminCharts extends StatelessWidget {
  final Map<String, int> data;
  const AdminCharts({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final keys = data.keys.toList();
    final values = data.values.toList();
    return GlassCard(
      child: SizedBox(
        height: 240,
        child: BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: (values.isEmpty ? 10 : values.reduce((a, b) => a > b ? a : b) + 5).toDouble(),
            barTouchData: BarTouchData(enabled: true),
            titlesData: FlTitlesData(
              leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 40)),
              bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, getTitlesWidget: (v, _) {
                final idx = v.toInt();
                if (idx < 0 || idx >= keys.length) return const SizedBox();
                return Text(keys[idx], style: const TextStyle(fontSize: 10));
              })),
              topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            ),
            borderData: FlBorderData(show: false),
            barGroups: List.generate(keys.length, (i) => BarChartGroupData(
              x: i,
              barRods: [BarChartRodData(toY: values[i].toDouble(), color: const Color(0xFFFF6B00), width: 20, borderRadius: BorderRadius.circular(4))],
            )),
          ),
        ),
      ),
    );
  }
}
