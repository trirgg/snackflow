import 'package:flutter_test/flutter_test.dart';
import 'package:snackflow/features/production/domain/models.dart';
import 'package:snackflow/features/production/domain/workflow.dart';
import 'package:snackflow/features/production/data/catalog.dart';

const admin = AppUser(
  id: 'admin',
  name: 'Admin',
  email: 'admin@test.invalid',
  role: Role.superAdmin,
);
const viewer = AppUser(
  id: 'viewer',
  name: 'Viewer',
  email: 'viewer@test.invalid',
  role: Role.viewer,
);
const warehouse = AppUser(
  id: 'warehouse',
  name: 'Warehouse',
  email: 'warehouse@test.invalid',
  role: Role.warehouse,
);
ProductionPlan draft() {
  final date = DateTime(2026, 12, 19);
  return ProductionPlan(
    id: newId(),
    productId: demoProducts.first.id,
    productName: demoProducts.first.label,
    pic: 'Rina',
    unit: 'kg',
    note: '',
    batch: Batch(
      newId(),
      'SIP-261219-001',
      date,
      date.add(const Duration(days: 270)),
    ),
    targetDate: date.add(const Duration(days: 1)),
    quantity: 800,
  );
}

ProductionPlan step(ProductionPlan p, PlanStatus s) =>
    Workflow.apply(p, 'transition', {'status': s.name}, admin);
void main() {
  test(
    'viewer cannot create',
    () => expect(
      () => Workflow.apply(null, 'create', draft().toJson(), viewer),
      throwsA(isA<WorkflowException>()),
    ),
  );
  test('status cannot skip and material readiness is required', () {
    final p = draft();
    expect(
      () => step(p, PlanStatus.inProduction),
      throwsA(isA<WorkflowException>()),
    );
    final checking = step(p, PlanStatus.materialChecking);
    expect(
      () => step(checking, PlanStatus.materialReady),
      throwsA(isA<WorkflowException>()),
    );
  });
  test('warehouse cannot change assigned quantities', () {
    final p = Workflow.apply(draft(), 'materials', {
      'items': materialTemplate().map((m) => m.toJson()).toList(),
    }, admin);
    final changed = p.materials
        .map((m) => {...m.toJson(), 'quantity': m.quantity + 1})
        .toList();
    expect(
      () => Workflow.apply(p, 'materials', {'items': changed}, warehouse),
      throwsA(isA<WorkflowException>()),
    );
  });
  test('complete production workflow with failed QC and later pass', () {
    var p = Workflow.apply(null, 'create', draft().toJson(), admin);
    p = step(p, PlanStatus.materialChecking);
    p = Workflow.apply(p, 'materials', {
      'items': materialTemplate()
          .map((m) => {...m.toJson(), 'status': 'ready'})
          .toList(),
    }, admin);
    p = step(p, PlanStatus.materialReady);
    expect(
      () => step(p, PlanStatus.manpowerAssigned),
      throwsA(isA<WorkflowException>()),
    );
    p = Workflow.apply(p, 'manpower', {
      'items': [
        ManpowerAssignment(
          newId(),
          'Operator 1',
          'Operator',
          'Shift A',
        ).toJson(),
      ],
    }, admin);
    p = step(p, PlanStatus.manpowerAssigned);
    p = step(p, PlanStatus.inProduction);
    p = Workflow.apply(
      p,
      'sample',
      SampleOutput(
        newId(),
        2,
        DateTime.now(),
        QcResult.fail,
        'Seal fail',
        'Admin',
      ).toJson(),
      admin,
    );
    p = step(p, PlanStatus.sampleOutput);
    expect(
      () => step(p, PlanStatus.qcApproved),
      throwsA(isA<WorkflowException>()),
    );
    p = Workflow.apply(
      p,
      'sample',
      SampleOutput(
        newId(),
        2,
        DateTime.now(),
        QcResult.pass,
        'Seal pass',
        'Admin',
      ).toJson(),
      admin,
    );
    p = step(p, PlanStatus.qcApproved);
    expect(
      () => step(p, PlanStatus.readyToExport),
      throwsA(isA<WorkflowException>()),
    );
    p = Workflow.apply(
      p,
      'export_info',
      ExportInfo(p.targetDate, 795, 100, 1000, 'Customer A').toJson(),
      admin,
    );
    p = step(p, PlanStatus.readyToExport);
    p = step(p, PlanStatus.exported);
    expect(p.status, PlanStatus.exported);
    expect(p.samples.length, 2);
    expect(p.history.length, p.version);
    expect(
      () => Workflow.apply(p, 'edit', {}, admin),
      throwsA(isA<WorkflowException>()),
    );
  });
  test('serialization roundtrip preserves batch and status', () {
    final p = draft();
    final round = ProductionPlan.fromJson(p.toJson());
    expect(round.toJson(), p.toJson());
  });
}
