import 'package:flutter/material.dart';

import '../../features/production/domain/models.dart';

const navy = Color(0xFF102B36);
const teal = Color(0xFF087E70);
const orange = Color(0xFFEBAA39);
ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: teal, brightness: brightness);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: brightness == Brightness.light
        ? const Color(0xFFF1F5F6)
        : const Color(0xFF101C21),
    appBarTheme: AppBarTheme(
      backgroundColor: brightness == Brightness.light
          ? const Color(0xFFF1F5F6)
          : const Color(0xFF101C21),
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    cardTheme: const CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
  );
}

Color statusColor(PlanStatus s) => switch (s) {
  PlanStatus.draft => const Color(0xFF64748B),
  PlanStatus.materialChecking => const Color(0xFFB7790B),
  PlanStatus.inProduction ||
  PlanStatus.manpowerAssigned ||
  PlanStatus.sampleOutput => const Color(0xFF2563EB),
  _ => const Color(0xFF07825F),
};

class StatusBadge extends StatelessWidget {
  final PlanStatus status;
  const StatusBadge(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).brightness == Brightness.dark
              ? Color.lerp(c, Colors.white, .5)
              : c,
        ),
      ),
    );
  }
}
