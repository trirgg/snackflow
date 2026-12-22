import 'package:flutter/material.dart' hide Material;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/theme/theme.dart';
import '../domain/models.dart';
import '../domain/workflow.dart';
import 'widgets.dart';
import 'plan_form.dart';

class PlanDetail extends ConsumerStatefulWidget {
  final String id;
  const PlanDetail(this.id, {super.key});
  @override
  ConsumerState<PlanDetail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<PlanDetail> {
  bool working = false;
  Future<void> apply(String action, Json data) async {
    if (working) return;
    setState(() => working = true);
    try {
      await ref
          .read(productionRepositoryProvider)
          .command(widget.id, action, data);
      if (mounted) {
        notify(context, tr(context, 'Perubahan disimpan', 'Change saved'));
        ref.read(syncProvider)();
      }
    } catch (e) {
      if (mounted) notify(context, e.toString());
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> transition(
    ProductionPlan p,
    PlanStatus next,
    AppUser user,
  ) async {
    try {
      Workflow.validateTransition(p, next, user);
    } catch (e) {
      notify(context, e.toString());
      return;
    }
    if (await confirm(
      context,
      'Update status',
      '${p.status.label} → ${next.label}?',
    ))
      await apply('transition', {'status': next.name});
  }

  Future<Json?> fields(
    String title,
    List<(String, String, TextInputType)> definitions, {
    List<(String, List<String>, String)> picks = const [],
  }) async {
    final controllers = definitions
        .map((d) => TextEditingController(text: d.$2))
        .toList();
    final values = {for (final p in picks) p.$1: p.$3};
    final response = await showDialog<Json>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, onChange) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < definitions.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      controller: controllers[i],
                      keyboardType: definitions[i].$3,
                      decoration: InputDecoration(labelText: definitions[i].$1),
                    ),
                  ),
                for (final p in picks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DropdownButtonFormField<String>(
                      value: values[p.$1],
                      decoration: InputDecoration(labelText: p.$1),
                      items: p.$2
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                      onChanged: (v) => onChange(() => values[p.$1] = v!),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(tr(c, 'Batal', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, {
                for (int i = 0; i < definitions.length; i++)
                  definitions[i].$1: controllers[i].text,
                ...values,
              }),
              child: Text(tr(c, 'Simpan', 'Save')),
            ),
          ],
        ),
      ),
    );
    for (final controller in controllers) {
      controller.dispose();
    }
    return response;
  }

  Future<void> addMaterial(ProductionPlan p) async {
    late List<Material> catalog;
    try {
      catalog = await ref.read(materialsProvider.future);
    } catch (e) {
      if (mounted) notify(context, e.toString());
      return;
    }
    if (!mounted) return;
    final available = catalog
        .where((m) => !p.materials.any((x) => x.materialId == m.id))
        .toList();
    if (available.isEmpty) {
      notify(context, 'No additional materials');
      return;
    }
    final data = await fields(
      'Add material',
      [
        ('Quantity', '', TextInputType.number),
        ('Notes', '', TextInputType.text),
      ],
      picks: [
        (
          'Material',
          available.map((e) => e.name).toList(),
          available.first.name,
        ),
      ],
    );
    if (data == null) return;
    final quantity = double.tryParse(data['Quantity']) ?? 0;
    if (quantity <= 0) {
      notify(context, 'Enter positive quantity');
      return;
    }
    final m = available.firstWhere((e) => e.name == data['Material']);
    await apply('materials', {
      'items': [
        ...p.materials.map((e) => e.toJson()),
        ProductionMaterial(
          id: newId(),
          materialId: m.id,
          name: m.name,
          unit: m.unit,
          category: m.category,
          quantity: quantity,
          note: data['Notes'],
        ).toJson(),
      ],
      'audit_note': 'Added ${m.name}',
    });
  }

  Future<void> editMaterial(
    ProductionPlan p,
    ProductionMaterial m,
    bool canPlan,
    bool canReady,
  ) async {
    final data = await fields(
      m.name,
      [
        if (canPlan) ('Quantity', qty(m.quantity), TextInputType.number),
        ('Notes', m.note, TextInputType.text),
      ],
      picks: canReady
          ? [
              (
                'Status',
                MaterialStatus.values.map((e) => e.name).toList(),
                m.status.name,
              ),
            ]
          : const [],
    );
    if (data == null) return;
    final value = canPlan ? double.tryParse(data['Quantity']) ?? 0 : m.quantity;
    if (value <= 0) {
      notify(context, 'Enter positive quantity');
      return;
    }
    await apply('materials', {
      'items': p.materials
          .map(
            (e) => e.id == m.id
                ? {
                    ...e.toJson(),
                    'quantity': value,
                    'status': data['Status'] ?? m.status.name,
                    'note': data['Notes'],
                  }
                : e.toJson(),
          )
          .toList(),
      'audit_note':
          '${m.name}: ${m.status.name} → ${data['Status'] ?? m.status.name}',
    });
  }

  Future<void> addManpower(ProductionPlan p) async {
    final d = await fields(
      'Assign manpower',
      [('Name', '', TextInputType.text)],
      picks: [
        (
          'Role',
          ['Operator', 'Helper', 'Line Leader', 'Technician'],
          'Operator',
        ),
        ('Shift', ['Shift A', 'Shift B', 'Shift C'], 'Shift A'),
        ('Attendance', ['Present', 'Absent'], 'Present'),
      ],
    );
    if (d == null) return;
    if ((d['Name'] as String).trim().isEmpty) {
      notify(context, 'Name is required');
      return;
    }
    await apply('manpower', {
      'items': [
        ...p.manpower.map((m) => m.toJson()),
        ManpowerAssignment(
          newId(),
          d['Name'],
          d['Role'],
          d['Shift'],
          present: d['Attendance'] == 'Present',
        ).toJson(),
      ],
      'audit_note': 'Assigned ${d['Name']}',
    });
  }

  Future<void> addSample(ProductionPlan p, AppUser u) async {
    final d = await fields(
      'Sample output',
      [
        ('Quantity', '', TextInputType.number),
        ('QC notes', '', TextInputType.text),
      ],
      picks: [
        (
          'Result',
          u.can(Permission.approve)
              ? QcResult.values.map((e) => e.name).toList()
              : ['pending'],
          'pending',
        ),
      ],
    );
    if (d == null) return;
    final quantity = double.tryParse(d['Quantity']) ?? 0;
    if (quantity <= 0) {
      notify(context, 'Enter positive quantity');
      return;
    }
    await apply(
      'sample',
      SampleOutput(
        newId(),
        quantity,
        DateTime.now(),
        QcResult.values.byName(d['Result']),
        d['QC notes'],
        u.name,
      ).toJson(),
    );
  }

  Future<void> reviewSample(SampleOutput sample) async {
    final d = await fields(
      'Review sample',
      [('QC notes', sample.note, TextInputType.text)],
      picks: [
        ('Result', ['pass', 'fail', 'conditional'], 'pass'),
      ],
    );
    if (d == null) return;
    if (await confirm(context, 'Record QC decision?', d['Result']))
      await apply('review_sample', {
        'sample_id': sample.id,
        'result': d['Result'],
        'note': d['QC notes'],
        'audit_note': 'QC reviewed: ${d['Result']}',
      });
  }

  Future<void> setExport(ProductionPlan p) async {
    final today = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: today.isBefore(p.batch.productionDate)
          ? p.batch.productionDate
          : today,
      firstDate: p.batch.productionDate,
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final e = p.exportInfo;
    final d = await fields('Ready to export', [
      (
        'Final quantity',
        e == null ? '' : qty(e.quantity),
        TextInputType.number,
      ),
      ('Cartons', '${e?.cartons ?? 0}', TextInputType.number),
      ('Inner boxes', '${e?.innerBoxes ?? 0}', TextInputType.number),
      ('Shipping / customer', e?.note ?? '', TextInputType.text),
    ]);
    if (d == null) return;
    final q = double.tryParse(d['Final quantity']) ?? 0;
    final cartons = int.tryParse(d['Cartons']) ?? -1;
    final boxes = int.tryParse(d['Inner boxes']) ?? -1;
    if (q <= 0 || cartons < 0 || boxes < 0) {
      notify(context, 'Invalid quantity or packaging');
      return;
    }
    await apply(
      'export_info',
      ExportInfo(date, q, cartons, boxes, d['Shipping / customer']).toJson(),
    );
  }

  @override
  Widget build(BuildContext c) {
    final user = ref.watch(userProvider);
    final data = ref.watch(planProvider);
    return data.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, s) =>
          Scaffold(appBar: AppBar(), body: EmptyState('Error', e.toString())),
      data: (list) {
        final p = list.where((p) => p.id == widget.id).firstOrNull;
        if (p == null)
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(
              'Plan not found',
              'Refresh the production list.',
            ),
          );
        final next = p.status.index < 8
            ? PlanStatus.values[p.status.index + 1]
            : null;
        final canPlan = user.can(Permission.plan);
        final canReady = user.can(Permission.materials) && p.status.index <= 1;
        final canAssign =
            user.can(Permission.assignMaterials) && p.status.index <= 1;
        final canMat = canReady || canAssign;
        final canMan = user.can(Permission.manpower) && p.status.index <= 2;
        final canSample =
            user.can(Permission.sample) &&
            (p.status == PlanStatus.inProduction ||
                p.status == PlanStatus.sampleOutput);
        final canExport =
            user.can(Permission.export) &&
            p.status == PlanStatus.qcApproved &&
            p.latestPass;
        final error = ref.watch(syncErrorProvider);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Batch detail'),
            actions: [
              if (canPlan && p.status == PlanStatus.draft)
                IconButton(
                  tooltip: 'Edit',
                  onPressed: () => Navigator.push(
                    c,
                    MaterialPageRoute(builder: (_) => PlanForm(original: p)),
                  ),
                  icon: const Icon(Icons.edit_outlined),
                ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: ref.read(syncProvider),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          bottomNavigationBar:
              next != null && user.can(Workflow.permissionFor(next))
              ? SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: FilledButton.icon(
                      onPressed: working
                          ? null
                          : () => transition(p, next, user),
                      icon: const Icon(Icons.arrow_forward),
                      label: Text(
                        '${tr(c, 'Lanjut', 'Move to')} · ${next.label}',
                      ),
                    ),
                  ),
                )
              : null,
          body: RefreshIndicator(
            onRefresh: ref.read(syncProvider),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (working) const LinearProgressIndicator(),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: navy,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.batch.code,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        p.productName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 24,
                        ),
                      ),
                      const SizedBox(height: 12),
                      StatusBadge(p.status),
                      const SizedBox(height: 18),
                      Text(
                        '${qty(p.quantity)} ${p.unit}  ·  PIC ${p.pic}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Production ${dateKey(p.batch.productionDate)}\nEXP ${dateKey(p.batch.expiryDate)}  •  Due ${dateKey(p.targetDate)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          height: 1.5,
                        ),
                      ),
                      if (p.note.isNotEmpty)
                        Text(
                          p.note,
                          style: const TextStyle(color: Colors.white70),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (error != null &&
                    !ref.read(productionRepositoryProvider).demo)
                  Section(
                    'Sync pending',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          error,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                        ),
                        TextButton(
                          onPressed: () async {
                            if (await confirm(
                              c,
                              'Discard local changes?',
                              'Perubahan plan yang belum tersinkron akan dihapus.',
                            )) {
                              try {
                                await ref
                                    .read(productionRepositoryProvider)
                                    .discardLocalChanges(p.id);
                                if (mounted) ref.read(syncProvider)();
                              } catch (e) {
                                if (mounted) notify(c, e.toString());
                              }
                            }
                          },
                          child: const Text('Reload server version'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                Section(
                  tr(c, 'Alur produksi', 'Production workflow'),
                  Column(
                    children: PlanStatus.values.map((status) {
                      final done = status.index < p.status.index;
                      final current = status == p.status;
                      return Row(
                        children: [
                          SizedBox(
                            width: 28,
                            child: Icon(
                              done
                                  ? Icons.check_circle
                                  : current
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: done
                                  ? teal
                                  : current
                                  ? statusColor(status)
                                  : Theme.of(c).colorScheme.outline,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                status.label,
                                style: TextStyle(
                                  fontWeight: current
                                      ? FontWeight.w800
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                Section(
                  'Material checklist',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${p.materials.where((m) => m.status == MaterialStatus.ready).length}/${p.materials.length} ready',
                      ),
                      if (p.materials.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('No materials assigned.'),
                        ),
                      for (final category in MaterialCategory.values)
                        if (p.materials.any((m) => m.category == category)) ...[
                          const SizedBox(height: 10),
                          Text(
                            category.name.toUpperCase(),
                            style: Theme.of(c).textTheme.labelMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          ...p.materials
                              .where((m) => m.category == category)
                              .map(
                                (m) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    m.status == MaterialStatus.ready
                                        ? Icons.check_circle
                                        : Icons.pending_outlined,
                                    color: m.status == MaterialStatus.ready
                                        ? teal
                                        : Colors.orange,
                                  ),
                                  title: Text(m.name),
                                  subtitle: Text(
                                    '${qty(m.quantity)} ${m.unit} · ${m.status.name}${m.note.isEmpty ? '' : '\n${m.note}'}',
                                  ),
                                  trailing: canMat
                                      ? const Icon(Icons.edit_outlined)
                                      : null,
                                  onTap: canMat
                                      ? () => editMaterial(
                                          p,
                                          m,
                                          canAssign,
                                          canReady,
                                        )
                                      : null,
                                ),
                              ),
                        ],
                      if (canMat)
                        Wrap(
                          spacing: 8,
                          children: [
                            if (canAssign)
                              OutlinedButton.icon(
                                onPressed: working
                                    ? null
                                    : () => addMaterial(p),
                                icon: const Icon(Icons.add),
                                label: const Text('Add material'),
                              ),
                            if (canReady && p.materials.isNotEmpty)
                              FilledButton.tonal(
                                onPressed: working
                                    ? null
                                    : () async {
                                        if (await confirm(
                                          c,
                                          'Mark all Ready?',
                                          'Pastikan material fisik sudah lengkap.',
                                        ))
                                          await apply('materials', {
                                            'items': p.materials
                                                .map(
                                                  (e) => {
                                                    ...e.toJson(),
                                                    'status': 'ready',
                                                  },
                                                )
                                                .toList(),
                                            'audit_note': 'Bulk mark Ready',
                                          });
                                      },
                                child: const Text('Mark all Ready'),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Section(
                  'Manpower',
                  Column(
                    children: [
                      if (p.manpower.isEmpty)
                        const Text('No manpower assigned.'),
                      ...p.manpower.map(
                        (m) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            child: Icon(Icons.person_outline),
                          ),
                          title: Text(m.name),
                          subtitle: Text(
                            '${m.job} · ${m.shift} · ${m.present ? 'Present' : 'Absent'}',
                          ),
                          trailing: canMan
                              ? IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () async {
                                    if (await confirm(
                                      c,
                                      'Remove assignment?',
                                      m.name,
                                    ))
                                      await apply('manpower', {
                                        'items': p.manpower
                                            .where((e) => e.id != m.id)
                                            .map((e) => e.toJson())
                                            .toList(),
                                        'audit_note': 'Removed ${m.name}',
                                      });
                                  },
                                )
                              : null,
                        ),
                      ),
                      if (canMan)
                        OutlinedButton.icon(
                          onPressed: working ? null : () => addManpower(p),
                          icon: const Icon(Icons.person_add_alt),
                          label: const Text('Assign worker'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Section(
                  'Sample output & QC',
                  Column(
                    children: [
                      if (p.samples.isEmpty) const Text('No samples yet.'),
                      ...p.samples.reversed.map(
                        (s) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            s.result == QcResult.pass
                                ? Icons.verified_outlined
                                : s.result == QcResult.fail
                                ? Icons.error_outline
                                : Icons.science_outlined,
                            color: s.result == QcResult.fail
                                ? Colors.red
                                : s.result == QcResult.pass
                                ? teal
                                : Colors.orange,
                          ),
                          title: Text(
                            '${s.result.name.toUpperCase()} · ${qty(s.quantity)} ${p.unit}',
                          ),
                          subtitle: Text(
                            '${s.at.toLocal().toString().substring(0, 16)} · ${s.inspector}\n${s.note}',
                          ),
                          trailing:
                              canSample &&
                                  user.can(Permission.approve) &&
                                  (s.result == QcResult.pending ||
                                      s.result == QcResult.conditional)
                              ? IconButton(
                                  tooltip: 'Review sample',
                                  onPressed: () => reviewSample(s),
                                  icon: const Icon(Icons.fact_check_outlined),
                                )
                              : null,
                        ),
                      ),
                      if (canSample)
                        OutlinedButton.icon(
                          onPressed: working ? null : () => addSample(p, user),
                          icon: const Icon(Icons.science_outlined),
                          label: const Text('Input sample / QC'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Section(
                  'Ready to export',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (p.exportInfo == null)
                        const Text('Export information not yet recorded.')
                      else
                        Text(
                          'Ready: ${dateKey(p.exportInfo!.date)}\nFinal: ${qty(p.exportInfo!.quantity)} ${p.unit}\n${p.exportInfo!.cartons} cartons · ${p.exportInfo!.innerBoxes} inner boxes\n${p.exportInfo!.note}',
                        ),
                      if (canExport)
                        OutlinedButton.icon(
                          onPressed: working ? null : () => setExport(p),
                          icon: const Icon(Icons.local_shipping_outlined),
                          label: const Text('Set export details'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Section(
                  'Activity log',
                  Column(
                    children: p.history.reversed
                        .map(
                          (a) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.history),
                            title: Text('${a.actor} · ${a.action}'),
                            subtitle: Text(
                              '${a.at.toLocal().toString().substring(0, 16)}${a.note.isEmpty ? '' : '\n${a.note}'}',
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
