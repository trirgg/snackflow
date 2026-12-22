import 'package:flutter/material.dart';
import 'package:snackflow/features/production/domain/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/preferences.dart';
import '../production/presentation/widgets.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final user = ref.watch(userProvider);
    final mode = ref.watch(themeProvider);
    final locale = ref.watch(localeProvider);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Section(
          'Profile',
          Column(
            children: [
              CircleAvatar(
                radius: 30,
                child: Text(
                  user.name.isEmpty ? '?' : user.name[0],
                  style: const TextStyle(fontSize: 24),
                ),
              ),
              const SizedBox(height: 12),
              Text(user.name, style: Theme.of(c).textTheme.titleLarge),
              Text(user.email),
              Text(user.role.label),
              const SizedBox(height: 10),
              const Chip(label: Text('Active')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Section(
          tr(c, 'Preferensi', 'Preferences'),
          Column(
            children: [
              DropdownButtonFormField<ThemeMode>(
                value: mode,
                decoration: const InputDecoration(labelText: 'Theme'),
                items: ThemeMode.values
                    .map((m) => DropdownMenuItem(value: m, child: Text(m.name)))
                    .toList(),
                onChanged: (m) {
                  if (m != null) {
                    ref.read(themeProvider.notifier).state = m;
                    ref.read(preferencesProvider).setString('theme', m.name);
                  }
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: locale.languageCode,
                decoration: const InputDecoration(labelText: 'Language'),
                items: const [
                  DropdownMenuItem(value: 'id', child: Text('Indonesia')),
                  DropdownMenuItem(value: 'en', child: Text('English')),
                ],
                onChanged: (v) {
                  if (v != null) {
                    ref.read(localeProvider.notifier).state = Locale(v);
                    ref.read(preferencesProvider).setString('locale', v);
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () async {
            if (await confirm(
              c,
              'Logout?',
              tr(
                c,
                'Perubahan offline tetap tersimpan pada perangkat ini.',
                'Offline changes remain stored on this device.',
              ),
            )) {
              try {
                await ref.read(sessionProvider.notifier).logout();
              } catch (e) {
                if (c.mounted) notify(c, e.toString());
              }
            }
          },
          icon: const Icon(Icons.logout),
          label: const Text('Logout'),
        ),
      ],
    );
  }
}
