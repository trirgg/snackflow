import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/theme.dart';
import '../production/domain/models.dart';
import '../production/presentation/widgets.dart';
import '../production/presentation/plan_detail.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  final VoidCallback openPlans, createPlan;
  const DashboardScreen({
    required this.openPlans,
    required this.createPlan,
    super.key,
  });
  @override
  ConsumerState<DashboardScreen> createState() => _DashboardState();
}

class _DashboardState extends ConsumerState<DashboardScreen> {
  bool week = true;
  @override
  Widget build(BuildContext c) {
    final user = ref.watch(userProvider);
    final plans = ref.watch(planProvider);
    return RefreshIndicator(
      onRefresh: ref.read(syncProvider),
      child: plans.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => EmptyState('Gagal memuat', e.toString()),
        data: (all) {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final monday = today.subtract(Duration(days: today.weekday - 1));
          final list = all
              .where(
                (p) => week
                    ? !p.batch.productionDate.isBefore(monday) &&
                          p.batch.productionDate.isBefore(
                            monday.add(const Duration(days: 7)),
                          )
                    : dateKey(p.batch.productionDate) == dateKey(today),
              )
              .toList();
          final active = list
              .where((p) => p.status != PlanStatus.exported)
              .length;
          final ready = list
              .where((p) => p.status.index >= PlanStatus.readyToExport.index)
              .length;
          final alerts = all
              .where(
                (p) =>
                    p.status != PlanStatus.exported &&
                    (p.delayed ||
                        (p.status == PlanStatus.materialChecking &&
                            !p.materialsReady) ||
                        (p.samples.isNotEmpty &&
                            p.samples.last.result == QcResult.fail) ||
                        p.targetDate.difference(today).inDays <= 1),
              )
              .toList();
          final progress = list.isEmpty
              ? 0.0
              : list.fold<double>(0, (s, p) => s + p.status.index) /
                    (list.length * 8);
          final groups = [
            (
              PlanStatus.draft,
              'Draft',
              list.where((p) => p.status == PlanStatus.draft).length,
            ),
            (
              PlanStatus.materialChecking,
              'Material Checking',
              list.where((p) => p.status == PlanStatus.materialChecking).length,
            ),
            (
              PlanStatus.materialReady,
              'Material Ready',
              list
                  .where(
                    (p) =>
                        p.status == PlanStatus.materialReady ||
                        p.status == PlanStatus.manpowerAssigned,
                  )
                  .length,
            ),
            (
              PlanStatus.inProduction,
              'In Production',
              list.where((p) => p.status == PlanStatus.inProduction).length,
            ),
            (
              PlanStatus.sampleOutput,
              'Sample / QC',
              list
                  .where(
                    (p) =>
                        p.status == PlanStatus.sampleOutput ||
                        p.status == PlanStatus.qcApproved,
                  )
                  .length,
            ),
            (
              PlanStatus.readyToExport,
              'Ready to Export',
              list.where((p) => p.status == PlanStatus.readyToExport).length,
            ),
            (
              PlanStatus.exported,
              'Completed',
              list.where((p) => p.status == PlanStatus.exported).length,
            ),
          ];
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Text(
                tr(
                  c,
                  'Selamat datang, ${user.name.split(' ').first}',
                  'Welcome, ${user.name.split(' ').first}',
                ),
                style: Theme.of(c).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                '${user.role.label}  •  ${dateKey(today)}',
                style: Theme.of(c).textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [navy, Color(0xFF12685E)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.factory_outlined,
                          color: Colors.white70,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            tr(c, 'Ringkasan produksi', 'Production overview'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          week ? 'WEEK' : 'TODAY',
                          style: const TextStyle(
                            color: Color(0xFFEECA79),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        _Metric(
                          '${list.length}',
                          tr(c, 'Total plan', 'Total plans'),
                        ),
                        _Metric('$active', tr(c, 'Aktif', 'Active')),
                        _Metric('$ready', 'Export ready'),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(
                              c,
                              'Progres alur rata-rata',
                              'Average workflow progress',
                            ),
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ),
                        Text(
                          '${(progress * 100).round()}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    LinearProgressIndicator(
                      value: progress,
                      backgroundColor: Colors.white24,
                      color: orange,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(tr(c, 'Hari ini', 'Today')),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(tr(c, 'Minggu ini', 'This week')),
                  ),
                ],
                selected: {week},
                onSelectionChanged: (v) => setState(() => week = v.first),
              ),
              const SizedBox(height: 16),
              Text(
                tr(c, 'Status produksi', 'Production status'),
                style: Theme.of(c).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (c, b) => GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: b.maxWidth >= 700 ? 4 : 2,
                  childAspectRatio: 1.85,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  children: groups
                      .map(
                        (g) => Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: statusColor(g.$1),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        g.$2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(c).textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '${g.$3}',
                                  style: Theme.of(c).textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 16),
              if (user.can(Permission.plan))
                FilledButton.icon(
                  onPressed: widget.createPlan,
                  icon: const Icon(Icons.add),
                  label: Text(
                    tr(c, 'Buat production plan', 'Create production plan'),
                  ),
                ),
              const SizedBox(height: 14),
              Section(
                tr(c, 'Perlu perhatian', 'Needs attention'),
                alerts.isEmpty
                    ? Text(tr(c, 'Tidak ada alert aktif.', 'No active alerts.'))
                    : Column(
                        children: alerts
                            .take(4)
                            .map(
                              (p) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0xFFFFE4DC),
                                  child: Icon(
                                    Icons.priority_high,
                                    color: Color(0xFFB33F27),
                                  ),
                                ),
                                title: Text(p.batch.code),
                                subtitle: Text(
                                  p.delayed
                                      ? tr(c, 'Deadline terlewati', 'Overdue')
                                      : p.samples.isNotEmpty &&
                                            p.samples.last.result ==
                                                QcResult.fail
                                      ? 'QC Fail'
                                      : p.status == PlanStatus.materialChecking
                                      ? tr(
                                          c,
                                          'Material belum lengkap',
                                          'Material incomplete',
                                        )
                                      : tr(
                                          c,
                                          'Deadline mendekat',
                                          'Deadline near',
                                        ),
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => Navigator.push(
                                  c,
                                  MaterialPageRoute(
                                    builder: (_) => PlanDetail(p.id),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(c, 'Batch terbaru', 'Recent batches'),
                      style: Theme.of(c).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.openPlans,
                    child: Text(tr(c, 'Lihat semua', 'View all')),
                  ),
                ],
              ),
              ...list
                  .take(4)
                  .map(
                    (p) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: PlanTile(
                        p,
                        onTap: () => Navigator.push(
                          c,
                          MaterialPageRoute(builder: (_) => PlanDetail(p.id)),
                        ),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String value, label;
  const _Metric(this.value, this.label);
  @override
  Widget build(BuildContext c) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    ),
  );
}
