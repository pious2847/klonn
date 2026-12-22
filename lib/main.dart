import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'data/app_repository.dart';
import 'data/organisation_repository.dart';
import 'screens/klonn_shell.dart';
import 'screens/login_screen.dart';
import 'state/app_state.dart';
import 'design/klonn_tokens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize the local-first database and seed reference data once.
  final repo = AppRepository();
  try {
    if (!await repo.isSeeded()) await repo.seed();
    await repo.seedBeds();
    // Ensure the organisation spine exists and fill ward IDs on older data.
    final orgRepo = OrganisationRepository();
    await orgRepo.ensureSeed();
    await orgRepo.backfillUnitScopes();
  } catch (_) {
    // App must still start if storage is unavailable; screens show empty states.
  }

  final state = AppState();
  await state.load();
  runApp(
    ChangeNotifierProvider.value(value: state, child: const KlonnApp()),
  );
}

class KlonnApp extends StatelessWidget {
  const KlonnApp({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return MaterialApp(
      title: 'Klonn — by Tovo Labs',
      debugShowCheckedModeBanner: false,
      theme: KlonnTheme.light(a11y: app.a11y, density: app.density),
      home: app.signedIn
          ? const KlonnShell()
          : LoginScreen(onSignIn: () => context.read<AppState>().signIn()),
    );
  }
}
