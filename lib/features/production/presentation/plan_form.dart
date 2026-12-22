// import 'package:flutter/material.dart';
import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../domain/models.dart';
import 'widgets.dart';

class PlanForm extends ConsumerStatefulWidget {
  final ProductionPlan? original;
  const PlanForm({this.original, super.key});
  @override
  ConsumerState<PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends ConsumerState<PlanForm> {
  final key = GlobalKey<FormState>();
  late final TextEditingController quantity, pic, note;
  Product? product;
  String unit = 'kg';
  late DateTime date, target;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    final p = widget.original;
    quantity = TextEditingController(text: p == null ? '' : qty(p.quantity));
    pic = TextEditingController(text: p?.pic ?? '');
    note = TextEditingController(text: p?.note ?? '');
    date = p?.batch.productionDate ?? DateTime.now();
    target = p?.targetDate ?? DateTime.now().add(const Duration(days: 1));
    unit = p?.unit ?? 'kg';
  }

  @override
  void dispose() {
    quantity.dispose();
    pic.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> submit(BuildContext c) async {
    if (!(key.currentState?.validate() ?? false)) return;
    if (widget.original == null && product == null) {
      notify(c, 'Pilih produk');
      return;
    }
    if (dateKey(target).compareTo(dateKey(date)) < 0) {
      notify(c, 'Target tidak boleh sebelum tanggal produksi');
      return;
    }
    setState(() => saving = true);
    try {
      final repo = ref.read(productionRepositoryProvider);
      final original = widget.original;
      if (original != null) {
        await repo.command(original.id, 'edit', {
          'quantity': double.parse(quantity.text),
          'pic': pic.text.trim(),
          'note': note.text,
          'target_date': dateKey(target),
        });
      } else {
        final id = newId();
        final p = product!;
        final plan = ProductionPlan(
          id: id,
          productId: p.id,
          productName: p.label,
          pic: pic.text.trim(),
          unit: unit,
          note: note.text,
          batch: Batch(
            newId(),
            await repo.batchCode(p, date),
            DateTime(date.year, date.month, date.day),
            DateTime(
              date.year,
              date.month,
              date.day,
            ).add(Duration(days: p.shelfLifeDays)),
          ),
          targetDate: target,
          quantity: double.parse(quantity.text),
        );
        await repo.command(id, 'create', plan.toJson());
      }
      if (!mounted) return;
      ref.read(syncProvider)();
      Navigator.pop(c);
      notify(c, tr(c, 'Plan tersimpan', 'Plan saved'));
    } catch (e) {
      if (mounted) notify(c, e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final editing = widget.original != null;
    final user = ref.watch(userProvider);
    final products = ref.watch(productProvider);
    if (!user.can(Permission.plan))
      return const Scaffold(
        body: EmptyState('Access denied', 'No permission.'),
      );
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit plan' : tr(c, 'Plan baru', 'New plan')),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Form(
              key: key,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Section(
                    tr(c, 'Produk & target', 'Product & target'),
                    Column(
                      children: [
                        if (editing)
                          ListTile(
                            title: Text(widget.original!.productName),
                            subtitle: Text(widget.original!.batch.code),
                          )
                        else
                          products.when(
                            data: (list) => DropdownButtonFormField<Product>(
                              value: product,
                              decoration: const InputDecoration(
                                labelText: 'Product / variant',
                              ),
                              items: list
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p,
                                      child: Text(p.label),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) => setState(() => product = v),
                              validator: (v) => v == null ? 'Required' : null,
                            ),
                            loading: () => const LinearProgressIndicator(),
                            error: (e, s) => Text(e.toString()),
                          ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: quantity,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText: 'Target quantity',
                                ),
                                validator: (v) =>
                                    (double.tryParse(v ?? '') ?? 0) > 0
                                        ? null
                                        : 'Enter positive quantity',
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 95,
                              child: DropdownButtonFormField<String>(
                                value: unit,
                                items: ['kg', 'pcs']
                                    .map(
                                      (s) => DropdownMenuItem(
                                        value: s,
                                        child: Text(s),
                                      ),
                                    )
                                    .toList(),
                                onChanged: editing
                                    ? null
                                    : (v) => setState(() => unit = v!),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: pic,
                          decoration: const InputDecoration(labelText: 'PIC'),
                          validator: (v) =>
                              v == null || v.trim().isEmpty ? 'Required' : null,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Section(
                    tr(c, 'Jadwal produksi', 'Production schedule'),
                    Column(
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.calendar_today),
                          title: const Text('Production date'),
                          subtitle: Text(dateKey(date)),
                          trailing:
                              editing ? null : const Icon(Icons.edit_outlined),
                          onTap: editing
                              ? null
                              : () async {
                                  final d = await choose(c, date);
                                  if (d != null) setState(() => date = d);
                                },
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.event_available),
                          title: const Text('Target ready to export'),
                          subtitle: Text(dateKey(target)),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () async {
                            final d = await choose(c, target);
                            if (d != null) setState(() => target = d);
                          },
                        ),
                        if (product != null)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Estimated expiry'),
                            subtitle: Text(
                              dateKey(
                                date.add(
                                  Duration(days: product!.shelfLifeDays),
                                ),
                              ),
                            ),
                          ),
                        Text(
                          tr(
                            c,
                            'Batch code dibuat otomatis saat disimpan. Nomor sementara akan diganti setelah sync.',
                            'Batch code is generated automatically. Temporary codes are replaced after sync.',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Section(
                    tr(c, 'Catatan', 'Notes'),
                    TextFormField(
                      controller: note,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: tr(
                          c,
                          'Instruksi produksi…',
                          'Production instructions…',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: saving ? null : () => submit(c),
                    icon: const Icon(Icons.check),
                    label: Text(
                      saving ? 'Saving…' : tr(c, 'Simpan plan', 'Save plan'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<DateTime?> choose(BuildContext c, DateTime initial) => showDatePicker(
        context: c,
        initialDate: initial,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );
}
