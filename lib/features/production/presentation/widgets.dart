import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import '../domain/models.dart';

String tr(BuildContext c, String id, String en) =>
    Localizations.localeOf(c).languageCode == 'en' ? en : id;
String qty(num n) => n.toStringAsFixed(n == n.roundToDouble() ? 0 : 2);
String shortDate(DateTime d) => dateKey(d);
void notify(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
Future<bool> confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr(c, 'Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr(c, 'Konfirmasi', 'Confirm')),
          ),
        ],
      ),
    ) ??
    false;

class Section extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? action;
  const Section(this.title, this.child, {super.key, this.action});
  @override
  Widget build(BuildContext c) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(c).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              if (action != null) action!,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  final String title, message;
  final IconData icon;
  const EmptyState(
    this.title,
    this.message, {
    super.key,
    this.icon = Icons.inbox_outlined,
  });
  @override
  Widget build(BuildContext c) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Theme.of(c).colorScheme.outline),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(c).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class PlanTile extends StatelessWidget {
  final ProductionPlan plan;
  final VoidCallback onTap;
  const PlanTile(this.plan, {required this.onTap, super.key});
  @override
  Widget build(BuildContext c) {
    final p = plan;
    final color = Theme.of(c).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: color.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.inventory_2_outlined,
                      color: color.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.productName,
                          style: Theme.of(c).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          p.batch.code,
                          style: Theme.of(c).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 13),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  StatusBadge(p.status),
                  if (p.delayed)
                    const Chip(
                      label: Text('Delayed'),
                      avatar: Icon(
                        Icons.warning_amber,
                        color: Colors.red,
                        size: 16,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: (p.status.index + 1) / PlanStatus.values.length,
                borderRadius: BorderRadius.circular(4),
                color: statusColor(p.status),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${qty(p.quantity)} ${p.unit}  ·  PIC ${p.pic}',
                      style: Theme.of(c).textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    'Due ${shortDate(p.targetDate)}',
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
