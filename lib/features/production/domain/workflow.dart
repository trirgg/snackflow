import 'models.dart';

class WorkflowException implements Exception {
  final String message;
  const WorkflowException(this.message);
  @override
  String toString() => message;
}

class Workflow {
  static void require(bool condition, String message) {
    if (!condition) throw WorkflowException(message);
  }

  static Permission permissionFor(PlanStatus next) => switch (next) {
    PlanStatus.materialChecking => Permission.plan,
    PlanStatus.materialReady => Permission.materials,
    PlanStatus.manpowerAssigned => Permission.manpower,
    PlanStatus.inProduction => Permission.production,
    PlanStatus.sampleOutput => Permission.sample,
    PlanStatus.qcApproved => Permission.approve,
    PlanStatus.readyToExport || PlanStatus.exported => Permission.export,
    PlanStatus.draft => Permission.plan,
  };
  static void validateTransition(
    ProductionPlan p,
    PlanStatus next,
    AppUser user,
  ) {
    require(
      next.index == p.status.index + 1,
      'Status harus mengikuti urutan workflow.',
    );
    require(user.can(permissionFor(next)), 'Role tidak memiliki izin.');
    if (next == PlanStatus.materialReady)
      require(p.materialsReady, 'Semua material harus Ready.');
    if (next == PlanStatus.manpowerAssigned)
      require(p.manpower.isNotEmpty, 'Assign minimal satu pekerja.');
    if (next == PlanStatus.sampleOutput)
      require(p.samples.isNotEmpty, 'Input minimal satu sample.');
    if (next == PlanStatus.qcApproved)
      require(p.latestPass, 'Sample terakhir wajib QC Pass.');
    if (next == PlanStatus.readyToExport)
      require(
        p.latestPass && p.exportInfo != null && p.exportInfo!.quantity > 0,
        'QC Pass dan informasi export wajib diisi.',
      );
  }

  static ProductionPlan apply(
    ProductionPlan? previous,
    String action,
    Json data,
    AppUser user,
  ) {
    require(user.active, 'Akun tidak aktif.');
    late ProductionPlan p;
    if (action == 'create') {
      require(
        previous == null && user.can(Permission.plan),
        'Tidak diizinkan membuat plan.',
      );
      p = ProductionPlan.fromJson(data);
      require(
        p.status == PlanStatus.draft &&
            p.quantity > 0 &&
            p.pic.trim().isNotEmpty &&
            dateKey(p.targetDate).compareTo(dateKey(p.batch.productionDate)) >=
                0,
        'Data plan tidak valid.',
      );
    } else {
      require(previous != null, 'Plan tidak ditemukan.');
      p = previous!;
      require(
        p.status != PlanStatus.exported,
        'Plan selesai tidak dapat diubah.',
      );
      switch (action) {
        case 'edit':
          require(
            user.can(Permission.plan) && p.status == PlanStatus.draft,
            'Edit hanya untuk Draft.',
          );
          p = p.patch({
            'quantity': data['quantity'],
            'target_date': data['target_date'],
            'note': data['note'],
            'pic': data['pic'],
          });
          require(
            p.quantity > 0 &&
                p.pic.trim().isNotEmpty &&
                dateKey(p.targetDate)
                        .compareTo(dateKey(p.batch.productionDate)) >=
                    0,
            'Data plan tidak valid.',
          );
          break;
        case 'materials':
          require(
            (user.can(Permission.materials) ||
                    user.can(Permission.assignMaterials)) &&
                p.status.index <= PlanStatus.materialChecking.index,
            'Material dikunci setelah Ready.',
          );
          final oldMaterials = p.materials;
          p = p.patch({'materials': data['items']});
          require(
            p.materials.every((m) => m.quantity > 0) &&
                p.materials.map((m) => m.materialId).toSet().length ==
                    p.materials.length,
            'Quantity material harus positif dan material unik.',
          );
          if (!user.can(Permission.assignMaterials)) {
            require(
              oldMaterials.length == p.materials.length &&
                  p.materials.every(
                    (m) => oldMaterials.any(
                      (old) =>
                          old.id == m.id &&
                          old.materialId == m.materialId &&
                          old.quantity == m.quantity &&
                          old.unit == m.unit &&
                          old.name == m.name &&
                          old.category == m.category,
                    ),
                  ),
              'Warehouse hanya dapat mengubah status dan catatan.',
            );
          }
          if (!user.can(Permission.materials)) {
            require(
              p.materials.every(
                (m) =>
                    m.status ==
                    (oldMaterials
                            .where((old) => old.id == m.id)
                            .firstOrNull
                            ?.status ??
                        MaterialStatus.notReady),
              ),
              'Planner tidak dapat menandai kesiapan material.',
            );
          }
          break;
        case 'manpower':
          require(
            user.can(Permission.manpower) &&
                p.status.index <= PlanStatus.materialReady.index,
            'Manpower sudah dikunci.',
          );
          p = p.patch({'manpower': data['items']});
          require(
            p.manpower.every((m) => m.name.trim().isNotEmpty),
            'Nama pekerja wajib diisi.',
          );
          break;
        case 'sample':
          require(
            user.can(Permission.sample) &&
                (p.status == PlanStatus.inProduction ||
                    p.status == PlanStatus.sampleOutput),
            'Sample hanya saat produksi/QC.',
          );
          final s = SampleOutput.fromJson(data);
          require(
            s.quantity > 0 &&
                (s.result == QcResult.pending || user.can(Permission.approve)),
            'Sample tidak valid.',
          );
          p = p.patch({
            'samples': [...p.samples.map((s) => s.toJson()), s.toJson()],
          });
          break;
        case 'review_sample':
          require(
            user.can(Permission.approve) &&
                (p.status == PlanStatus.inProduction ||
                    p.status == PlanStatus.sampleOutput),
            'Review hanya untuk QC / Supervisor.',
          );
          final result = QcResult.values.byName(data['result']);
          final sample = p.samples
              .where((s) => s.id == data['sample_id'])
              .firstOrNull;
          require(
            sample != null &&
                (sample.result == QcResult.pending ||
                    sample.result == QcResult.conditional) &&
                result != QcResult.pending,
            'Sample tidak bisa direview.',
          );
          p = p.patch({
            'samples': p.samples
                .map(
                  (s) => s.id == data['sample_id']
                      ? {
                          ...s.toJson(),
                          'result': result.name,
                          'note': data['note'],
                          'inspector': user.name,
                        }
                      : s.toJson(),
                )
                .toList(),
          });
          break;
        case 'export_info':
          require(
            user.can(Permission.export) &&
                p.status == PlanStatus.qcApproved &&
                p.latestPass,
            'QC Pass wajib sebelum export.',
          );
          final e = ExportInfo.fromJson(data);
          require(
            e.quantity > 0 &&
                e.cartons >= 0 &&
                e.innerBoxes >= 0 &&
                !e.date.isBefore(p.batch.productionDate),
            'Informasi export tidak valid.',
          );
          p = p.patch({'export_info': e.toJson()});
          break;
        case 'transition':
          final next = PlanStatus.values.byName(data['status']);
          validateTransition(p, next, user);
          p = p.patch({'status': next.name});
          break;
        default:
          throw const WorkflowException('Aksi tidak dikenal.');
      }
    }
    return p.patch({
      'version': (previous?.version ?? 0) + 1,
      'history': [
        ...p.history.map((a) => a.toJson()),
        ActivityLog(
          newId(),
          user.name,
          action,
          data['status'] ?? data['audit_note'] ?? '',
          DateTime.now(),
        ).toJson(),
      ],
    });
  }
}
