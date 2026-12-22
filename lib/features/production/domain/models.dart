import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;
String newId() => const Uuid().v4();
String dateKey(DateTime d) => d.toLocal().toIso8601String().substring(0, 10);
DateTime parseDate(dynamic s) => DateTime.parse(s as String);
double number(dynamic v) => (v as num).toDouble();
List<Json> objects(dynamic v) =>
    (v as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

enum Role { superAdmin, planner, supervisor, warehouse, qc, viewer }

enum Permission {
  view,
  plan,
  assignMaterials,
  materials,
  manpower,
  production,
  sample,
  approve,
  export,
  manageUsers,
}

extension RolePermissions on Role {
  bool allows(Permission p) =>
      p == Permission.view ||
      this == Role.superAdmin ||
      switch (this) {
        Role.planner => {
          Permission.plan,
          Permission.manpower,
          Permission.assignMaterials,
        }.contains(p),
        Role.supervisor => {
          Permission.production,
          Permission.sample,
          Permission.approve,
          Permission.export,
        }.contains(p),
        Role.warehouse => p == Permission.materials,
        Role.qc => p == Permission.sample || p == Permission.approve,
        _ => false,
      };
  String get label => switch (this) {
    Role.superAdmin => 'Super Admin',
    Role.planner => 'Production Planner',
    Role.supervisor => 'Supervisor Produksi',
    Role.warehouse => 'Warehouse / Material',
    Role.qc => 'Quality Control',
    Role.viewer => 'Viewer / Management',
  };
}

class AppUser {
  final String id, name, email;
  final Role role;
  final bool active;
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.active = true,
  });
  factory AppUser.fromJson(Json j) => AppUser(
    id: j['id'],
    name: j['name'],
    email: j['email'],
    role: Role.values.byName(j['role']),
    active: j['active'] ?? true,
  );
  Json toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'role': role.name,
    'active': active,
  };
  bool can(Permission p) => active && role.allows(p);
}

enum PlanStatus {
  draft,
  materialChecking,
  materialReady,
  manpowerAssigned,
  inProduction,
  sampleOutput,
  qcApproved,
  readyToExport,
  exported,
}

extension StatusLabel on PlanStatus {
  String get label => switch (this) {
    PlanStatus.draft => 'Draft',
    PlanStatus.materialChecking => 'Material Checking',
    PlanStatus.materialReady => 'Material Ready',
    PlanStatus.manpowerAssigned => 'Manpower Assigned',
    PlanStatus.inProduction => 'In Production',
    PlanStatus.sampleOutput => 'Sample Pending',
    PlanStatus.qcApproved => 'QC Approved',
    PlanStatus.readyToExport => 'Ready to Export',
    PlanStatus.exported => 'Exported / Completed',
  };
}

enum MaterialCategory { base, cream, packaging }

enum MaterialStatus { notReady, partial, ready }

enum QcResult { pending, pass, fail, conditional }

class Product {
  final String id, brand, variant, code;
  final int shelfLifeDays;
  const Product(
    this.id,
    this.brand,
    this.variant,
    this.code,
    this.shelfLifeDays,
  );
  String get label => '$brand · $variant';
  factory Product.fromJson(Json j) => Product(
    j['id'],
    j['brand'],
    j['variant'],
    j['code'],
    j['shelf_life_days'],
  );
  Json toJson() => {
    'id': id,
    'brand': brand,
    'variant': variant,
    'code': code,
    'shelf_life_days': shelfLifeDays,
  };
}

class Material {
  final String id, name, unit;
  final MaterialCategory category;
  final double? currentStock;
  const Material(
    this.id,
    this.name,
    this.unit,
    this.category, {
    this.currentStock,
  });
  factory Material.fromJson(Json j) => Material(
    j['id'],
    j['name'],
    j['unit'],
    MaterialCategory.values.byName(j['category']),
    currentStock: (j['current_stock'] as num?)?.toDouble(),
  );
  Json toJson() => {
    'id': id,
    'name': name,
    'unit': unit,
    'category': category.name,
    'current_stock': currentStock,
  };
}

class Batch {
  final String id, code;
  final DateTime productionDate, expiryDate;
  const Batch(this.id, this.code, this.productionDate, this.expiryDate);
  factory Batch.fromJson(Json j) => Batch(
    j['id'],
    j['code'],
    parseDate(j['production_date']),
    parseDate(j['expiry_date']),
  );
  Json toJson() => {
    'id': id,
    'code': code,
    'production_date': dateKey(productionDate),
    'expiry_date': dateKey(expiryDate),
  };
}

class ProductionMaterial {
  final String id, materialId, name, unit, note;
  final MaterialCategory category;
  final double quantity;
  final MaterialStatus status;
  const ProductionMaterial({
    required this.id,
    required this.materialId,
    required this.name,
    required this.unit,
    required this.category,
    required this.quantity,
    this.status = MaterialStatus.notReady,
    this.note = '',
  });
  factory ProductionMaterial.fromJson(Json j) => ProductionMaterial(
    id: j['id'],
    materialId: j['material_id'],
    name: j['name'],
    unit: j['unit'],
    category: MaterialCategory.values.byName(j['category']),
    quantity: number(j['quantity']),
    status: MaterialStatus.values.byName(j['status']),
    note: j['note'] ?? '',
  );
  Json toJson() => {
    'id': id,
    'material_id': materialId,
    'name': name,
    'unit': unit,
    'category': category.name,
    'quantity': quantity,
    'status': status.name,
    'note': note,
  };
}

class ManpowerAssignment {
  final String id, name, job, shift;
  final bool present;
  const ManpowerAssignment(
    this.id,
    this.name,
    this.job,
    this.shift, {
    this.present = true,
  });
  factory ManpowerAssignment.fromJson(Json j) => ManpowerAssignment(
    j['id'],
    j['name'],
    j['job'],
    j['shift'],
    present: j['present'] ?? true,
  );
  Json toJson() => {
    'id': id,
    'name': name,
    'job': job,
    'shift': shift,
    'present': present,
  };
}

class SampleOutput {
  final String id, note, inspector;
  final double quantity;
  final DateTime at;
  final QcResult result;
  const SampleOutput(
    this.id,
    this.quantity,
    this.at,
    this.result,
    this.note,
    this.inspector,
  );
  factory SampleOutput.fromJson(Json j) => SampleOutput(
    j['id'],
    number(j['quantity']),
    parseDate(j['at']),
    QcResult.values.byName(j['result']),
    j['note'] ?? '',
    j['inspector'] ?? '',
  );
  Json toJson() => {
    'id': id,
    'quantity': quantity,
    'at': at.toUtc().toIso8601String(),
    'result': result.name,
    'note': note,
    'inspector': inspector,
  };
}

class ExportInfo {
  final DateTime date;
  final double quantity;
  final int cartons, innerBoxes;
  final String note;
  const ExportInfo(
    this.date,
    this.quantity,
    this.cartons,
    this.innerBoxes,
    this.note,
  );
  factory ExportInfo.fromJson(Json j) => ExportInfo(
    parseDate(j['date']),
    number(j['quantity']),
    j['cartons'],
    j['inner_boxes'],
    j['note'] ?? '',
  );
  Json toJson() => {
    'date': dateKey(date),
    'quantity': quantity,
    'cartons': cartons,
    'inner_boxes': innerBoxes,
    'note': note,
  };
}

class ActivityLog {
  final String id, actor, action, note;
  final DateTime at;
  const ActivityLog(this.id, this.actor, this.action, this.note, this.at);
  factory ActivityLog.fromJson(Json j) => ActivityLog(
    j['id'],
    j['actor'],
    j['action'],
    j['note'] ?? '',
    parseDate(j['at']),
  );
  Json toJson() => {
    'id': id,
    'actor': actor,
    'action': action,
    'note': note,
    'at': at.toUtc().toIso8601String(),
  };
}

class ProductionPlan {
  final String id, productId, productName, pic, unit, note;
  final Batch batch;
  final DateTime targetDate;
  final double quantity;
  final PlanStatus status;
  final int version;
  final List<ProductionMaterial> materials;
  final List<ManpowerAssignment> manpower;
  final List<SampleOutput> samples;
  final ExportInfo? exportInfo;
  final List<ActivityLog> history;
  const ProductionPlan({
    required this.id,
    required this.productId,
    required this.productName,
    required this.pic,
    required this.unit,
    required this.note,
    required this.batch,
    required this.targetDate,
    required this.quantity,
    this.status = PlanStatus.draft,
    this.version = 0,
    this.materials = const [],
    this.manpower = const [],
    this.samples = const [],
    this.exportInfo,
    this.history = const [],
  });
  factory ProductionPlan.fromJson(Json j) => ProductionPlan(
    id: j['id'],
    productId: j['product_id'],
    productName: j['product_name'],
    pic: j['pic'],
    unit: j['unit'],
    note: j['note'] ?? '',
    batch: Batch.fromJson(j['batch']),
    targetDate: parseDate(j['target_date']),
    quantity: number(j['quantity']),
    status: PlanStatus.values.byName(j['status']),
    version: j['version'] ?? 0,
    materials: objects(j['materials'])
        .map(ProductionMaterial.fromJson)
        .toList(),
    manpower: objects(j['manpower']).map(ManpowerAssignment.fromJson).toList(),
    samples: objects(j['samples']).map(SampleOutput.fromJson).toList(),
    exportInfo: j['export_info'] == null
        ? null
        : ExportInfo.fromJson(j['export_info']),
    history: objects(j['history']).map(ActivityLog.fromJson).toList(),
  );
  Json toJson() => {
    'id': id,
    'product_id': productId,
    'product_name': productName,
    'pic': pic,
    'unit': unit,
    'note': note,
    'batch': batch.toJson(),
    'target_date': dateKey(targetDate),
    'quantity': quantity,
    'status': status.name,
    'version': version,
    'materials': materials.map((e) => e.toJson()).toList(),
    'manpower': manpower.map((e) => e.toJson()).toList(),
    'samples': samples.map((e) => e.toJson()).toList(),
    'export_info': exportInfo?.toJson(),
    'history': history.map((e) => e.toJson()).toList(),
  };
  ProductionPlan patch(Json changes) =>
      ProductionPlan.fromJson({...toJson(), ...changes});
  bool get materialsReady =>
      materials.isNotEmpty &&
      materials.every((m) => m.status == MaterialStatus.ready);
  bool get latestPass =>
      samples.isNotEmpty && samples.last.result == QcResult.pass;
  bool get delayed =>
      status != PlanStatus.exported &&
      targetDate.isBefore(
        DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day),
      );
}
