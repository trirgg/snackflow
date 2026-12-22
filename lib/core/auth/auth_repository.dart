import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../features/production/domain/models.dart';
import '../db/store.dart';

class AuthRepository {
  final sb.SupabaseClient? client;
  final StoreDb db;
  AuthRepository(this.client, this.db);
  bool get demo => client == null;
  static const demoPassword = 'Demo123!';
  static final defaultUsers = Role.values
      .map(
        (r) => AppUser(
          id: 'demo-${r.name}',
          name: switch (r) {
            Role.superAdmin => 'Admin Pabrik',
            Role.planner => 'Rina Planner',
            Role.supervisor => 'Budi Supervisor',
            Role.warehouse => 'Andi Warehouse',
            Role.qc => 'Dewi QC',
            Role.viewer => 'Management',
          },
          email: '${r.name.toLowerCase()}@demo.snackflow.id',
          role: r,
        ),
      )
      .toList();
  Future<List<AppUser>> users() async {
    if (demo) {
      final raw = await db.getValue('demo.users');
      return raw == null
          ? defaultUsers
          : objects(jsonDecode(raw)).map(AppUser.fromJson).toList();
    }
    final rows = await client!.from('profiles').select().order('name');
    return rows.map(AppUser.fromJson).toList();
  }

  Future<AppUser?> restore() async {
    if (demo) return null;
    final uid = client!.auth.currentUser?.id;
    if (uid == null) return null;
    return profile(uid, allowCache: true);
  }

  Future<AppUser> profile(String uid, {bool allowCache = false}) async {
    if (demo) return (await users()).firstWhere((u) => u.id == uid);
    late AppUser u;
    try {
      final row = await client!
          .from('profiles')
          .select()
          .eq('id', uid)
          .single();
      u = AppUser.fromJson(row);
      await db.setValue('profile.$uid', jsonEncode(u.toJson()));
    } catch (e) {
      final cache = allowCache ? await db.getValue('profile.$uid') : null;
      if (cache == null) rethrow;
      u = AppUser.fromJson(jsonDecode(cache));
    }
    if (!u.active) throw StateError('Akun nonaktif.');
    return u;
  }

  Future<AppUser> login(String email, String password) async {
    if (demo) {
      final list = await users();
      final u = list
          .where((u) => u.email.toLowerCase() == email.trim().toLowerCase())
          .firstOrNull;
      final custom = u == null
          ? null
          : await db.getValue('demo.password.${u.id}');
      if (u == null || password != (custom ?? demoPassword) || !u.active)
        throw StateError('Email atau password salah, atau akun nonaktif.');
      return u;
    }
    final result = await client!.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    try {
      return await profile(result.user!.id);
    } catch (_) {
      await client!.auth.signOut();
      rethrow;
    }
  }

  Future<void> forgot(String email) async {
    if (demo) throw StateError('Reset email hanya tersedia pada Supabase.');
    await client!.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: 'io.snackflow.app://login-callback',
    );
  }

  Future<void> updatePassword(String password) async {
    if (demo) throw StateError('Tidak tersedia dalam mode demo.');
    await client!.auth.updateUser(sb.UserAttributes(password: password));
  }

  Future<void> logout() async {
    if (!demo) await client!.auth.signOut(scope: sb.SignOutScope.local);
  }

  Future<void> saveUser(AppUser actor, AppUser user, {String? password}) async {
    if (!actor.can(Permission.manageUsers)) throw StateError('Tidak berizin.');
    if (actor.id == user.id && (!user.active || user.role != Role.superAdmin))
      throw StateError('Tidak dapat menonaktifkan admin sendiri.');
    if (demo) {
      final list = await users();
      await db.setValue(
        'demo.users',
        jsonEncode([
          ...list.where((u) => u.id != user.id).map((u) => u.toJson()),
          user.toJson(),
        ]),
      );
      if (password != null)
        await db.setValue('demo.password.${user.id}', password);
    } else {
      final response = await client!.functions.invoke(
        'manage-user',
        body: {'user': user.toJson(), 'password': password},
      );
      if (response.status >= 300)
        throw StateError('Gagal menyimpan user: ${response.data}');
    }
  }
}
