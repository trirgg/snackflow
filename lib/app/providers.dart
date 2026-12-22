import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:connectivity_plus/connectivity_plus.dart';

import '../core/auth/auth_repository.dart';
import '../core/db/store.dart';
import '../features/production/domain/models.dart';
import '../features/production/data/production_repository.dart';

final clientProvider = Provider<sb.SupabaseClient?>((ref) => null);
final dbProvider = Provider<StoreDb>((ref) {
  final db = StoreDb();
  ref.onDispose(db.close);
  return db;
});
final authRepositoryProvider = Provider(
  (ref) => AuthRepository(ref.watch(clientProvider), ref.watch(dbProvider)),
);
final sessionProvider =
    StateNotifierProvider<SessionController, AsyncValue<AppUser?>>(
      (ref) => SessionController(ref.watch(authRepositoryProvider)),
    );

class SessionController extends StateNotifier<AsyncValue<AppUser?>> {
  final AuthRepository auth;
  SessionController(this.auth) : super(const AsyncLoading()) {
    restore();
  }
  Future<void> restore() async {
    state = await AsyncValue.guard(auth.restore);
  }

  Future<void> login(String email, String password) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => auth.login(email, password));
  }

  Future<void> logout() async {
    await auth.logout();
    state = const AsyncData(null);
  }

  void revoke() {
    state = const AsyncData(null);
  }
}

final userProvider = Provider<AppUser>(
  (ref) => ref.watch(sessionProvider).valueOrNull!,
);
final productionRepositoryProvider =
    Provider.autoDispose<OfflineProductionRepository>((ref) {
      final user = ref.watch(userProvider);
      return OfflineProductionRepository(
        ref.watch(dbProvider),
        user,
        ref.watch(clientProvider),
      );
    });
final planProvider = StreamProvider.autoDispose<List<ProductionPlan>>((
  ref,
) async* {
  final repo = ref.watch(productionRepositoryProvider);
  await repo.initialize();
  yield* repo.watch();
});
final pendingProvider = StreamProvider.autoDispose<int>(
  (ref) => ref.watch(productionRepositoryProvider).pending(),
);
final productProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(productionRepositoryProvider).products(),
);
final materialsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(productionRepositoryProvider).materialCatalog(),
);
final syncErrorProvider = StateProvider<String?>((ref) => null);
final syncProvider = Provider.autoDispose<Future<void> Function()>((ref) {
  final repo = ref.watch(productionRepositoryProvider);
  bool running = false;
  bool disposed = false;
  Future<void> sync() async {
    if (running) return;
    running = true;
    try {
      if (!repo.demo) {
        final row = await repo.client!
            .from('profiles')
            .select('active')
            .eq('id', repo.user.id)
            .single();
        if (row['active'] != true) {
          if (!disposed) {
            final auth = ref.read(authRepositoryProvider);
            final session = ref.read(sessionProvider.notifier);
            await auth.logout();
            session.revoke();
          }
          return;
        }
      }
      await repo.refresh();
      if (!disposed) ref.read(syncErrorProvider.notifier).state = null;
    } catch (e) {
      if (!disposed && !repo.demo)
        ref.read(syncErrorProvider.notifier).state = e.toString();
    } finally {
      running = false;
    }
  }

  final sub = Connectivity().onConnectivityChanged.listen((results) {
    if (results.any((r) => r != ConnectivityResult.none)) unawaited(sync());
  });
  final timer = Timer.periodic(
    const Duration(seconds: 30),
    (_) => unawaited(sync()),
  );
  ref.onDispose(() {
    disposed = true;
    sub.cancel();
    timer.cancel();
  });
  return sync;
});
