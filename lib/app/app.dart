import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../core/theme/theme.dart';
import '../core/auth/auth_repository.dart';
import '../features/production/domain/models.dart';
import '../features/production/presentation/widgets.dart';
import '../features/production/presentation/plan_form.dart';
import '../features/production/presentation/plan_list.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/reports/reports.dart';
import '../features/settings/profile_screen.dart';
import '../features/admin/admin_screen.dart';
import 'providers.dart';
import 'preferences.dart';

class SnackFlowApp extends ConsumerWidget {
  const SnackFlowApp({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) => MaterialApp(
    title: 'SnackFlow',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    themeMode: ref.watch(themeProvider),
    locale: ref.watch(localeProvider),
    supportedLocales: const [Locale('id'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: const SessionGate(),
  );
}

class SessionGate extends ConsumerStatefulWidget {
  const SessionGate({super.key});
  @override
  ConsumerState<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends ConsumerState<SessionGate> {
  StreamSubscription<sb.AuthState>? sub;
  bool recovery = false;
  @override
  void initState() {
    super.initState();
    sub = ref.read(clientProvider)?.auth.onAuthStateChange.listen((event) {
      if (event.event == sb.AuthChangeEvent.passwordRecovery && mounted)
        setState(() => recovery = true);
      if (event.event == sb.AuthChangeEvent.signedOut && mounted)
        ref.read(sessionProvider.notifier).restore();
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final state = ref.watch(sessionProvider);
    if (recovery)
      return Scaffold(
        appBar: AppBar(title: const Text('Reset password')),
        body: Center(
          child: FilledButton(
            onPressed: () async {
              final controller = TextEditingController();
              final pwd = await showDialog<String>(
                context: c,
                builder: (d) => AlertDialog(
                  title: const Text('New password'),
                  content: TextField(controller: controller, obscureText: true),
                  actions: [
                    FilledButton(
                      onPressed: () => Navigator.pop(d, controller.text),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              );
              controller.dispose();
              if (pwd == null || pwd.length < 10) return;
              try {
                await ref.read(authRepositoryProvider).updatePassword(pwd);
                await ref.read(sessionProvider.notifier).restore();
                if (mounted) setState(() => recovery = false);
              } catch (e) {
                if (c.mounted) notify(c, e.toString());
              }
            },
            child: const Text('Set new password'),
          ),
        ),
      );
    return state.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, s) => LoginScreen(error: e.toString()),
      data: (user) => user == null
          ? const LoginScreen()
          : HomeShell(key: ValueKey(user.id), user: user),
    );
  }
}

class LoginScreen extends ConsumerStatefulWidget {
  final String? error;
  const LoginScreen({this.error, super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginState();
}

class _LoginState extends ConsumerState<LoginScreen> {
  final email = TextEditingController(), password = TextEditingController();
  bool hide = true;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final auth = ref.watch(authRepositoryProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 450),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: teal,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.factory_outlined,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'SnackFlow',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 25,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                Text(
                  tr(
                    c,
                    'Kontrol produksi\ndalam satu aplikasi.',
                    'Production control\nin one app.',
                  ),
                  style: Theme.of(c).textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w900, height: 1.12),
                ),
                const SizedBox(height: 10),
                Text(
                  tr(
                    c,
                    'Masuk untuk memantau batch Siip & Ah.',
                    'Sign in to manage Siip & Ah batches.',
                  ),
                ),
                const SizedBox(height: 26),
                TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    prefixIcon: Icon(Icons.alternate_email),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: hide,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => hide = !hide),
                      icon: Icon(
                        hide
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                if (widget.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      widget.error!,
                      style: TextStyle(color: Theme.of(c).colorScheme.error),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () async {
                      if (!email.text.contains('@')) {
                        notify(c, 'Enter your email first');
                        return;
                      }
                      try {
                        await auth.forgot(email.text);
                        if (c.mounted)
                          notify(c, 'Check your email for reset instructions.');
                      } catch (e) {
                        if (c.mounted) notify(c, e.toString());
                      }
                    },
                    child: Text(tr(c, 'Lupa password?', 'Forgot password?')),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => ref
                      .read(sessionProvider.notifier)
                      .login(email.text, password.text),
                  icon: const Icon(Icons.login),
                  label: Text(tr(c, 'Masuk', 'Sign in')),
                ),
                if (auth.demo) ...[
                  const SizedBox(height: 22),
                  Section(
                    'Demo workspace',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Offline demo · password: Demo123!'),
                        const SizedBox(height: 10),
                        ...AuthRepository.defaultUsers.map(
                          (u) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: OutlinedButton(
                              onPressed: () => ref
                                  .read(sessionProvider.notifier)
                                  .login(u.email, AuthRepository.demoPassword),
                              child: Text(u.role.label),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HomeShell extends ConsumerStatefulWidget {
  final AppUser user;
  const HomeShell({required this.user, super.key});
  @override
  ConsumerState<HomeShell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<HomeShell> {
  late int selected;
  @override
  void initState() {
    super.initState();
    selected =
        widget.user.role == Role.warehouse ||
            widget.user.role == Role.qc ||
            widget.user.role == Role.supervisor
        ? 1
        : 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(syncProvider)();
    });
  }

  @override
  Widget build(BuildContext c) {
    ref.watch(syncProvider);
    final p = ref.watch(pendingProvider).valueOrNull ?? 0;
    final error = ref.watch(syncErrorProvider);
    final demo = ref.watch(authRepositoryProvider).demo;
    final entries = <(IconData, String, Widget)>[
      (
        Icons.dashboard_outlined,
        'Dashboard',
        DashboardScreen(
          openPlans: () => setState(
            () => selected = widget.user.role == Role.viewer ? 1 : 1,
          ),
          createPlan: () => Navigator.push(
            c,
            MaterialPageRoute(builder: (_) => const PlanForm()),
          ),
        ),
      ),
      if (widget.user.role != Role.viewer)
        (Icons.list_alt_outlined, 'Plans', const PlanList()),
      (
        Icons.bar_chart_outlined,
        tr(c, 'Laporan', 'Reports'),
        const ReportScreen(),
      ),
      if (widget.user.can(Permission.manageUsers))
        (Icons.group_outlined, 'Users', const AdminScreen()),
      (Icons.person_outline, 'Profile', const ProfileScreen()),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.factory_outlined, color: teal),
            SizedBox(width: 8),
            Text('SnackFlow', style: TextStyle(fontWeight: FontWeight.w900)),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ActionChip(
              avatar: Icon(
                demo
                    ? Icons.science_outlined
                    : error != null
                    ? Icons.cloud_off
                    : Icons.cloud_done_outlined,
                size: 18,
              ),
              label: Text(
                demo
                    ? 'DEMO'
                    : p > 0
                    ? '$p pending'
                    : error != null
                    ? 'Offline'
                    : 'Synced',
              ),
              onPressed: ref.read(syncProvider),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (error != null)
            MaterialBanner(
              content: Text(
                tr(
                  c,
                  'Sinkronisasi tertunda. Data lokal tetap tersedia.',
                  'Sync delayed. Local data remains available.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: ref.read(syncProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (c, box) {
                final wide = box.maxWidth >= 820;
                return Row(
                  children: [
                    if (wide)
                      NavigationRail(
                        selectedIndex: selected,
                        onDestinationSelected: (i) =>
                            setState(() => selected = i),
                        labelType: NavigationRailLabelType.all,
                        destinations: entries
                            .map(
                              (e) => NavigationRailDestination(
                                icon: Icon(e.$1),
                                label: Text(e.$2),
                              ),
                            )
                            .toList(),
                      ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1050),
                          child: entries[selected].$3,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: MediaQuery.sizeOf(c).width >= 820
          ? null
          : NavigationBar(
              selectedIndex: selected,
              onDestinationSelected: (i) => setState(() => selected = i),
              destinations: entries
                  .map(
                    (e) => NavigationDestination(icon: Icon(e.$1), label: e.$2),
                  )
                  .toList(),
            ),
    );
  }
}
