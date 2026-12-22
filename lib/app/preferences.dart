import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final preferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(),
);
final themeProvider = StateProvider<ThemeMode>(
  (ref) => ThemeMode.values.byName(
    ref.watch(preferencesProvider).getString('theme') ?? 'system',
  ),
);
final localeProvider = StateProvider<Locale>(
  (ref) => Locale(ref.watch(preferencesProvider).getString('locale') ?? 'id'),
);
