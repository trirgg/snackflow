import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snackflow/core/db/store.dart';
import 'package:snackflow/features/production/data/production_repository.dart';
import 'package:snackflow/features/production/data/catalog.dart';
import 'package:snackflow/features/production/domain/models.dart';

void main() {
  test('demo seeds once, persists commands and separates scopes', () async {
    final db = StoreDb.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const u = AppUser(
      id: 'test',
      name: 'Admin',
      email: 'admin@test.invalid',
      role: Role.superAdmin,
    );
    final repo = OfflineProductionRepository(db, u, null);
    await repo.initialize();
    await repo.initialize();
    final plans = await repo.watch().first;
    expect(plans.length, 8);
    final p = plans.firstWhere((e) => e.status == PlanStatus.draft);
    await repo.command(p.id, 'transition', {'status': 'materialChecking'});
    expect(
      (await db.getPlan('demo', p.id))!.status,
      PlanStatus.materialChecking,
    );
    expect(await db.watchPending('demo').first, 0);
    expect(await db.watchPlans('other').first, isEmpty);
    expect(
      await repo.batchCode(demoProducts.first, DateTime(2026, 12, 19)),
      startsWith('SIP-261219-'),
    );
  });
  test(
    'pending commands and snapshot are atomic in Drift transaction',
    () async {
      final db = StoreDb.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final p = demoPlans().first;
      await db.transaction(() async {
        await db.putPlan('user-a', p);
        await db.enqueue('user-a', p.id, p.version, 'transition', {
          'status': 'sampleOutput',
        });
      });
      expect(await db.watchPending('user-a').first, 1);
      expect(await db.watchPending('user-b').first, 0);
      expect((await db.commands('user-a')).single.expectedVersion, p.version);
    },
  );
}
