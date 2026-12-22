import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/db/store.dart';
import '../domain/models.dart';
import '../domain/workflow.dart';
import 'catalog.dart';

abstract interface class ProductionRepository {
  Stream<List<ProductionPlan>> watch();
  Stream<int> pending();
  Future<void> initialize();
  Future<void> command(String id, String action, Json data);
  Future<void> refresh();
  Future<List<Product>> products();
  Future<List<Material>> materialCatalog();
}

class OfflineProductionRepository implements ProductionRepository {
  final StoreDb db;
  final AppUser user;
  final SupabaseClient? client;
  OfflineProductionRepository(this.db, this.user, this.client);
  String get scope => client == null ? 'demo' : user.id;
  bool get demo => client == null;
  Future<void>? _sync;
  @override
  Stream<List<ProductionPlan>> watch() => db.watchPlans(scope);
  @override
  Stream<int> pending() => db.watchPending(scope);
  @override
  Future<void> initialize() async {
    if (demo && await db.getValue('demo.seeded') == null) {
      await db.transaction(() async {
        for (final plan in demoPlans()) {
          await db.putPlan(scope, plan);
        }
        await db.setValue('demo.seeded', 'true');
      });
    }
  }

  @override
  Future<List<Product>> products() async {
    if (demo) return demoProducts;
    try {
      final rows = await client!
          .from('products')
          .select()
          .eq('active', true)
          .order('brand');
      await db.setValue('products.$scope', jsonEncode(rows));
      return rows.map(Product.fromJson).toList();
    } catch (_) {
      final raw = await db.getValue('products.$scope');
      if (raw == null) rethrow;
      return objects(jsonDecode(raw)).map(Product.fromJson).toList();
    }
  }

  @override
  Future<List<Material>> materialCatalog() async {
    if (demo) return demoMaterials;
    try {
      final rows = await client!.from('materials').select().order('name');
      await db.setValue('materials.$scope', jsonEncode(rows));
      return rows.map(Material.fromJson).toList();
    } catch (_) {
      final raw = await db.getValue('materials.$scope');
      if (raw == null) rethrow;
      return objects(jsonDecode(raw)).map(Material.fromJson).toList();
    }
  }

  @override
  Future<void> command(String id, String action, Json data) async {
    await db.transaction(() async {
      final old = await db.getPlan(scope, id);
      final updated = Workflow.apply(old, action, data, user);
      await db.putPlan(scope, updated);
      if (!demo) await db.enqueue(scope, id, old?.version ?? 0, action, data);
    });
  }

  Future<String> batchCode(Product p, DateTime date) async {
    final prefix =
        '${p.code}-${dateKey(date).substring(2).replaceAll('-', '')}';
    if (!demo) return '$prefix-TMP-${newId().substring(0, 8).toUpperCase()}';
    final plans = await watch().first;
    int max = 0;
    for (final plan in plans) {
      if (plan.batch.code.startsWith('$prefix-')) {
        final n = int.tryParse(plan.batch.code.split('-').last) ?? 0;
        if (n > max) max = n;
      }
    }
    return '$prefix-${(max + 1).toString().padLeft(3, '0')}';
  }

  @override
  Future<void> refresh() {
    if (demo) return Future.value();
    return _sync ??= _doSync().whenComplete(() => _sync = null);
  }

  Future<void> _doSync() async {
    final commands = await db.commands(scope);
    for (final c in commands) {
      final response = await client!.rpc(
        'apply_production_command',
        params: {
          'p_op_id': c.operationId,
          'p_plan_id': c.planId,
          'p_expected': c.expectedVersion,
          'p_action': c.action,
          'p_data': jsonDecode(c.body),
        },
      );
      final authoritative = ProductionPlan.fromJson(
        Map<String, dynamic>.from(response as Map),
      );
      await db.transaction(() async {
        await db.acknowledge(c.sequence);
        final remaining = await db.commands(scope);
        if (!remaining.any((x) => x.planId == c.planId))
          await db.putPlan(scope, authoritative);
      });
    }
    final rows = <Map<String, dynamic>>[];
    const pageSize = 500;
    for (int offset = 0; ; offset += pageSize) {
      final page = await client!
          .from('production_plans')
          .select('snapshot')
          .order('id')
          .range(offset, offset + pageSize - 1);
      rows.addAll(page);
      if (page.length < pageSize) break;
    }
    await db.transaction(() async {
      final dirty = (await db.commands(scope)).map((c) => c.planId).toSet();
      for (final row in rows) {
        final p = ProductionPlan.fromJson(
          Map<String, dynamic>.from(row['snapshot'] as Map),
        );
        if (!dirty.contains(p.id)) await db.putPlan(scope, p);
      }
    });
    await products();
    await materialCatalog();
  }

  Future<void> discardLocalChanges(String planId) async {
    if (demo) return;
    final row = await client!
        .from('production_plans')
        .select('snapshot')
        .eq('id', planId)
        .maybeSingle();
    await db.transaction(() async {
      await db.discardCommands(scope, planId);
      if (row == null) {
        await db.removePlan(scope, planId);
      } else {
        await db.putPlan(
          scope,
          ProductionPlan.fromJson(
            Map<String, dynamic>.from(row['snapshot'] as Map),
          ),
        );
      }
    });
  }
}
