import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/production/domain/models.dart';
part 'store.g.dart';

class Snapshots extends Table {
  TextColumn get scope => text()();
  TextColumn get planId => text()();
  TextColumn get body => text()();
  @override
  Set<Column> get primaryKey => {scope, planId};
}

class PendingCommands extends Table {
  IntColumn get sequence => integer().autoIncrement()();
  TextColumn get scope => text()();
  TextColumn get operationId => text().unique()();
  TextColumn get planId => text()();
  IntColumn get expectedVersion => integer()();
  TextColumn get action => text()();
  TextColumn get body => text()();
}

class LocalValues extends Table {
  TextColumn get key => text()();
  TextColumn get body => text()();
  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [Snapshots, PendingCommands, LocalValues])
class StoreDb extends _$StoreDb {
  StoreDb()
    : super(
        LazyDatabase(() async {
          final dir = await getApplicationSupportDirectory();
          return NativeDatabase.createInBackground(
            File(p.join(dir.path, 'snackflow.sqlite')),
          );
        }),
      );
  StoreDb.forTesting(QueryExecutor executor) : super(executor);
  @override
  int get schemaVersion => 1;
  Stream<List<ProductionPlan>> watchPlans(String scope) =>
      (select(snapshots)..where((t) => t.scope.equals(scope))).watch().map(
        (rows) => rows
            .map((r) => ProductionPlan.fromJson(jsonDecode(r.body)))
            .toList(),
      );
  Future<ProductionPlan?> getPlan(String scope, String id) async {
    final row =
        await (select(snapshots)
              ..where((t) => t.scope.equals(scope) & t.planId.equals(id)))
            .getSingleOrNull();
    return row == null ? null : ProductionPlan.fromJson(jsonDecode(row.body));
  }

  Future<void> putPlan(String scope, ProductionPlan plan) async {
    await into(snapshots).insertOnConflictUpdate(
      SnapshotsCompanion.insert(
        scope: scope,
        planId: plan.id,
        body: jsonEncode(plan.toJson()),
      ),
    );
  }

  Future<List<PendingCommand>> commands(String scope) =>
      (select(pendingCommands)
            ..where((t) => t.scope.equals(scope))
            ..orderBy([(t) => OrderingTerm.asc(t.sequence)]))
          .get();
  Stream<int> watchPending(String scope) => (select(
    pendingCommands,
  )..where((t) => t.scope.equals(scope))).watch().map((rows) => rows.length);
  Future<void> enqueue(
    String scope,
    String id,
    int expected,
    String action,
    Json body,
  ) async {
    await into(pendingCommands).insert(
      PendingCommandsCompanion.insert(
        scope: scope,
        operationId: newId(),
        planId: id,
        expectedVersion: expected,
        action: action,
        body: jsonEncode(body),
      ),
    );
  }

  Future<void> acknowledge(int seq) async {
    await (delete(pendingCommands)..where((t) => t.sequence.equals(seq))).go();
  }

  Future<void> discardCommands(String scope, String planId) async {
    await (delete(
      pendingCommands,
    )..where((t) => t.scope.equals(scope) & t.planId.equals(planId))).go();
  }

  Future<void> removePlan(String scope, String planId) async {
    await (delete(
      snapshots,
    )..where((t) => t.scope.equals(scope) & t.planId.equals(planId))).go();
  }

  Future<String?> getValue(String key) async => (await (select(
    localValues,
  )..where((t) => t.key.equals(key))).getSingleOrNull())?.body;
  Future<void> setValue(String key, String value) async {
    await into(localValues).insertOnConflictUpdate(
      LocalValuesCompanion.insert(key: key, body: value),
    );
  }
}
