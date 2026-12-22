import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../production/domain/models.dart';
import '../production/presentation/widgets.dart';

class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});
  @override
  ConsumerState<AdminScreen> createState() => _AdminState();
}

class _AdminState extends ConsumerState<AdminScreen> {
  late Future<List<AppUser>> future;
  @override
  void initState() {
    super.initState();
    future = ref.read(authRepositoryProvider).users();
  }

  Future<void> edit(AppUser? user) async {
    final name = TextEditingController(text: user?.name);
    final email = TextEditingController(text: user?.email);
    final password = TextEditingController();
    var role = user?.role ?? Role.viewer;
    var active = user?.active ?? true;
    final save = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(user == null ? 'New user' : 'Edit user'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: email,
                  enabled: user == null,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 10),
                if (user == null) ...[
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Temporary password',
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                DropdownButtonFormField<Role>(
                  isExpanded: true,
                  value: role,
                  items: Role.values
                      .map(
                        (r) => DropdownMenuItem(value: r, child: Text(r.label)),
                      )
                      .toList(),
                  onChanged: (v) => update(() => role = v!),
                ),
                SwitchListTile(
                  title: const Text('Active'),
                  value: active,
                  onChanged: (v) => update(() => active = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (save == true && mounted) {
      try {
        if (name.text.trim().isEmpty ||
            !email.text.contains('@') ||
            (user == null && password.text.length < 10))
          throw StateError(
            'Complete name/email and minimum 10 character password.',
          );
        await ref
            .read(authRepositoryProvider)
            .saveUser(
              ref.read(userProvider),
              AppUser(
                id: user?.id ?? newId(),
                name: name.text.trim(),
                email: email.text.trim(),
                role: role,
                active: active,
              ),
              password: user == null ? password.text : null,
            );
        if (mounted)
          setState(() => future = ref.read(authRepositoryProvider).users());
      } catch (e) {
        if (mounted) notify(context, e.toString());
      }
    }
    name.dispose();
    email.dispose();
    password.dispose();
  }

  @override
  Widget build(BuildContext c) {
    if (!ref.watch(userProvider).can(Permission.manageUsers))
      return const EmptyState('Access denied', 'Super Admin only');
    return FutureBuilder<List<AppUser>>(
      future: future,
      builder: (c, s) => s.hasError
          ? EmptyState('Error', s.error.toString())
          : !s.hasData
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'User management',
                        style: Theme.of(c).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => edit(null),
                      icon: const Icon(Icons.person_add),
                      label: const Text('New'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ...s.data!.map(
                  (u) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Text(u.name.isEmpty ? '?' : u.name[0]),
                        ),
                        title: Text(u.name),
                        subtitle: Text(
                          '${u.email}\n${u.role.label} · ${u.active ? 'Active' : 'Inactive'}',
                        ),
                        isThreeLine: true,
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: () => edit(u),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
