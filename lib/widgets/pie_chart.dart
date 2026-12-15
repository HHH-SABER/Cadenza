import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../models/brand.dart';
import '../models/sub_slice.dart';
import 'brand_logo.dart';

class SubsPie extends StatefulWidget {
  const SubsPie({super.key, required this.slices});

  final List<SubSlice> slices;

  @override
  State<SubsPie> createState() => _SubsPieState();
}

class _SubsPieState extends State<SubsPie> {
  int? touchedIndex;

  @override
  Widget build(BuildContext context) {
    return _buildChart(widget.slices);
  }

  Widget _buildChart(List<SubSlice> slices) {
    final total = slices.fold<double>(0, (a, b) => a + b.monthlyAmount);
    return RepaintBoundary(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: AspectRatio(
          aspectRatio: 1.2,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final minSide = math.min(
                constraints.maxWidth,
                constraints.maxHeight,
              );
              final baseRadius = (minSide * 0.30).clamp(52.0, 96.0);
              final centerRadius = baseRadius * 0.25;

              return PieChart(
                PieChartData(
                  sectionsSpace: 5,
                  centerSpaceRadius: centerRadius,
                  pieTouchData: PieTouchData(
                    touchCallback: (event, response) {
                      final next = !event.isInterestedForInteractions
                          ? null
                          : response?.touchedSection?.touchedSectionIndex;
                      if (next != touchedIndex) {
                        setState(() => touchedIndex = next);
                      }
                    },
                  ),
                  sections: List.generate(slices.length, (i) {
                    final s = slices[i];
                    final isTouched = i == touchedIndex;
                    final percent = total == 0
                        ? 0
                        : (s.monthlyAmount / total) * 100;
                    final sliceColor = Color(s.color);
                    final labelColor =
                        ThemeData.estimateBrightnessForColor(sliceColor) ==
                            Brightness.dark
                        ? Colors.white
                        : Colors.black87;
                    return PieChartSectionData(
                      color: sliceColor,
                      value: s.monthlyAmount,
                      title: '${percent.toStringAsFixed(2)}%',
                      titleStyle: TextStyle(
                        fontSize: isTouched ? 15 : 12,
                        fontWeight: FontWeight.w800,
                        color: labelColor,
                      ),
                      radius: isTouched ? baseRadius + 10 : baseRadius,
                      badgeWidget: _Badge(
                        name: s.name,
                        brand: s.brand,
                        borderColor: sliceColor,
                      ),
                      badgePositionPercentageOffset: 1.15,
                    );
                  }),
                ),
                duration: const Duration(milliseconds: 100),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.name, required this.borderColor, this.brand});
  final String name;
  final Color borderColor;
  final Brand? brand;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor, width: 2),
        boxShadow: const [
          BoxShadow(blurRadius: 6, offset: Offset(0, 2), spreadRadius: -1),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: SubLeadingIcon(
          name: name,
          brand: brand,
          color: borderColor,
          size: 24,
        ),
      ),
    );
  }
}
