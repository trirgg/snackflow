import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../domain/models.dart';
import 'widgets.dart';
import 'plan_detail.dart';
import 'plan_form.dart';

class PlanList extends ConsumerStatefulWidget {
  const PlanList({super.key});
  @override
  ConsumerState<PlanList> createState() => _PlanListState();
}

class _PlanListState extends ConsumerState<PlanList> {
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String query = '', brand = 'All', pic = 'All';
  PlanStatus? status;
  DateTime? date;
  bool ascending = false;
  @override
  Widget build(BuildContext c) {
    final plans = ref.watch(planProvider);
    final user = ref.watch(userProvider);
    return plans.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, s) => EmptyState('Gagal memuat', e.toString()),
      data: (all) {
        final pics = ['All', ...all.map((p) => p.pic).toSet()];
        final list =
            all
                .where(
                  (p) =>
                      (query.isEmpty ||
                          p.batch.code.toLowerCase().contains(
                            query.toLowerCase(),
                          )) &&
                      (brand == 'All' || p.productName.startsWith(brand)) &&
                      (status == null || p.status == status) &&
                      (date == null ||
                          dateKey(p.batch.productionDate) == dateKey(date!)) &&
                      (pic == 'All' || p.pic == pic),
                )
                .toList()
              ..sort(
                (a, b) => ascending
                    ? a.targetDate.compareTo(b.targetDate)
                    : b.targetDate.compareTo(a.targetDate),
              );
        return RefreshIndicator(
          onRefresh: ref.read(syncProvider),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(c, 'Production plans', 'Production plans'),
                      style: Theme.of(c).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (user.can(Permission.plan))
                    FilledButton.icon(
                      onPressed: () => Navigator.push(
                        c,
                        MaterialPageRoute(builder: (_) => const PlanForm()),
                      ),
                      icon: const Icon(Icons.add),
                      label: Text(tr(c, 'Baru', 'New')),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: search,
                onChanged: (v) => setState(() => query = v),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: tr(c, 'Cari batch code', 'Search batch code'),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  DropdownButton<String>(
                    value: brand,
                    items: ['All', 'Siip', 'Ah']
                        .map(
                          (v) => DropdownMenuItem(
                            value: v,
                            child: Text(v == 'All' ? 'All products' : v),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => brand = v!),
                  ),
                  DropdownButton<PlanStatus>(
                    value: status,
                    hint: const Text('All statuses'),
                    items: PlanStatus.values
                        .map(
                          (s) =>
                              DropdownMenuItem(value: s, child: Text(s.label)),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => status = v),
                  ),
                  DropdownButton<String>(
                    value: pics.contains(pic) ? pic : 'All',
                    items: pics
                        .map(
                          (v) => DropdownMenuItem(
                            value: v,
                            child: Text(v == 'All' ? 'All PIC' : v),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => pic = v!),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: c,
                        initialDate: date ?? DateTime.now(),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (d != null) setState(() => date = d);
                    },
                    icon: const Icon(Icons.calendar_month),
                    label: Text(date == null ? 'Date' : dateKey(date!)),
                  ),
                  IconButton(
                    tooltip: 'Sort deadline',
                    onPressed: () => setState(() => ascending = !ascending),
                    icon: Icon(
                      ascending ? Icons.arrow_upward : Icons.arrow_downward,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      search.clear();
                      query = '';
                      brand = 'All';
                      pic = 'All';
                      status = null;
                      date = null;
                    }),
                    child: const Text('Reset'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('${list.length} / ${all.length} plans'),
              const SizedBox(height: 12),
              if (list.isEmpty)
                EmptyState(
                  tr(c, 'Tidak ada plan', 'No plans'),
                  tr(
                    c,
                    'Ubah filter atau buat plan baru.',
                    'Change filters or create a plan.',
                  ),
                ),
              ...list.map(
                (p) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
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
          ),
        );
      },
    );
  }
}
