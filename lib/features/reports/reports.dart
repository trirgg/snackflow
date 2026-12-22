import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../production/presentation/widgets.dart';
import '../production/domain/models.dart';

class ReportScreen extends ConsumerWidget {
  const ReportScreen({super.key});
  static List<List<String>> rows(List<ProductionPlan> plans) => [
    [
      'Batch code',
      'Product',
      'Production date',
      'Expiry',
      'Target date',
      'Quantity',
      'Unit',
      'PIC',
      'Status',
    ],
    ...plans.map(
      (p) => [
        p.batch.code,
        p.productName,
        dateKey(p.batch.productionDate),
        dateKey(p.batch.expiryDate),
        dateKey(p.targetDate),
        qty(p.quantity),
        p.unit,
        p.pic,
        p.status.label,
      ],
    ),
  ];
  Future<void> export(
    BuildContext c,
    List<ProductionPlan> plans,
    bool pdf,
  ) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/production_plans_${dateKey(DateTime.now())}.${pdf ? 'pdf' : 'xlsx'}',
      );
      final data = rows(plans);
      if (pdf) {
        final doc = pw.Document();
        doc.addPage(
          pw.MultiPage(
            pageFormat: PdfPageFormat.a4.landscape,
            build: (_) => [
              pw.Text(
                'SNACKFLOW | Production plans',
                style: pw.TextStyle(
                  fontSize: 20,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 16),
              pw.TableHelper.fromTextArray(
                headers: data.first,
                data: data.skip(1).toList(),
                cellStyle: const pw.TextStyle(fontSize: 8),
                headerStyle: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        );
        await file.writeAsBytes(await doc.save());
      } else {
        final book = Excel.createExcel();
        final sheet = book['Plans'];
        book.setDefaultSheet('Plans');
        for (final row in data) {
          sheet.appendRow(row.map((s) => TextCellValue(s)).toList());
        }
        await file.writeAsBytes(book.encode()!);
      }
      if (!c.mounted) return;
      final box = c.findRenderObject() as RenderBox?;
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: 'Production plan report',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      );
    } catch (e) {
      if (c.mounted) notify(c, e.toString());
    }
  }

  @override
  Widget build(BuildContext c, WidgetRef ref) => ref
      .watch(planProvider)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => EmptyState('Error', e.toString()),
        data: (plans) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              tr(c, 'Laporan produksi', 'Production reports'),
              style: Theme.of(c).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Section(
              'Production plan register',
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${plans.length} plans · ${dateKey(DateTime.now())}'),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: plans.isEmpty
                        ? null
                        : () => export(c, plans, false),
                    icon: const Icon(Icons.table_chart_outlined),
                    label: const Text('Export Excel (.xlsx)'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: plans.isEmpty
                        ? null
                        : () => export(c, plans, true),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Export PDF'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Section(
              'Status summary',
              Column(
                children: PlanStatus.values
                    .map(
                      (s) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.label),
                        trailing: Text(
                          '${plans.where((p) => p.status == s).length}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      );
}
