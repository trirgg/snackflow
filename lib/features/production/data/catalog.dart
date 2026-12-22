import '../domain/models.dart';

const demoProducts = [
  Product(
    '10000000-0000-4000-8000-000000000001',
    'Siip',
    'Jagung Bakar',
    'SIP',
    270,
  ),
  Product('10000000-0000-4000-8000-000000000002', 'Siip', 'Keju', 'SIP', 270),
  Product('10000000-0000-4000-8000-000000000003', 'Ah', 'Cokelat', 'AH', 365),
  Product('10000000-0000-4000-8000-000000000004', 'Ah', 'Vanila', 'AH', 365),
];
const demoMaterials = [
  Material(
    '20000000-0000-4000-8000-000000000001',
    'Tepung jagung',
    'kg',
    MaterialCategory.base,
  ),
  Material(
    '20000000-0000-4000-8000-000000000002',
    'Gula',
    'kg',
    MaterialCategory.base,
  ),
  Material(
    '20000000-0000-4000-8000-000000000003',
    'Cream / coating',
    'kg',
    MaterialCategory.cream,
  ),
  Material(
    '20000000-0000-4000-8000-000000000004',
    'Roll Packaging',
    'roll',
    MaterialCategory.packaging,
  ),
  Material(
    '20000000-0000-4000-8000-000000000005',
    'Inner Box',
    'pcs',
    MaterialCategory.packaging,
  ),
  Material(
    '20000000-0000-4000-8000-000000000006',
    'Karton',
    'pcs',
    MaterialCategory.packaging,
  ),
];
List<ProductionMaterial> materialTemplate() =>
    List.generate(demoMaterials.length, (i) {
      final m = demoMaterials[i];
      return ProductionMaterial(
        id: newId(),
        materialId: m.id,
        name: m.name,
        unit: m.unit,
        category: m.category,
        quantity: [400, 80, 100, 12, 1000, 100][i].toDouble(),
      );
    });
List<ProductionPlan> demoPlans() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return List.generate(8, (i) {
    final product = demoProducts[i % 4];
    final date = today.add(Duration(days: i % 3 - 1));
    final id = newId();
    final status = [
      PlanStatus.inProduction,
      PlanStatus.materialChecking,
      PlanStatus.readyToExport,
      PlanStatus.sampleOutput,
      PlanStatus.draft,
      PlanStatus.materialReady,
      PlanStatus.manpowerAssigned,
      PlanStatus.exported,
    ][i];
    final mat = materialTemplate()
        .map(
          (m) => ProductionMaterial.fromJson({
            ...m.toJson(),
            'status': status.index >= PlanStatus.materialReady.index
                ? 'ready'
                : (i == 1 && m.category == MaterialCategory.packaging
                      ? 'partial'
                      : 'notReady'),
          }),
        )
        .toList();
    final code =
        '${product.code}-${dateKey(date).substring(2).replaceAll('-', '')}-${(i + 1).toString().padLeft(3, '0')}';
    return ProductionPlan(
      id: id,
      productId: product.id,
      productName: product.label,
      pic: ['Rina', 'Budi', 'Dewi', 'Andi'][i % 4],
      unit: 'kg',
      note: 'Produksi reguler · Line ${i % 2 + 1}',
      batch: Batch(
        newId(),
        code,
        date,
        date.add(Duration(days: product.shelfLifeDays)),
      ),
      targetDate: date.add(const Duration(days: 2)),
      quantity: 800 + i * 125.0,
      status: status,
      version: 1,
      materials: mat,
      manpower: status.index >= 3
          ? [
              ManpowerAssignment(
                newId(),
                'Andi Pratama',
                'Operator',
                'Shift A',
              ),
              ManpowerAssignment(newId(), 'Siti Rahma', 'Helper', 'Shift A'),
            ]
          : [],
      samples: status.index >= 5
          ? [
              SampleOutput(
                newId(),
                2,
                now,
                i == 3 ? QcResult.fail : QcResult.pass,
                i == 3 ? 'Seal perlu diperiksa' : 'Standar QC terpenuhi',
                'Dewi',
              ),
            ]
          : [],
      exportInfo: status.index >= 7
          ? ExportInfo(
              date.add(const Duration(days: 1)),
              795,
              100,
              1000,
              'Pengiriman reguler',
            )
          : null,
      history: [
        ActivityLog(
          newId(),
          'System',
          'create',
          'Demo batch',
          now.subtract(const Duration(days: 1)),
        ),
        ActivityLog(newId(), 'System', 'transition', status.label, now),
      ],
    );
  });
}
