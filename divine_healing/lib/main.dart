import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/env.dart';
import 'providers/audio_providers.dart';
import 'router.dart';
import 'services/analytics_service.dart';
import 'services/audio_handler.dart';
import 'services/auth_service.dart';
import 'services/engagement_store.dart';
import 'services/notification_service.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Before the first frame, so the splash can show the welcome step on a
  // first launch, and MainShell knows whether this is that first cold start
  // (no automatic paywall) or a later one.
  await EngagementStore.recordColdStart();

  // Firebase Analytics, for Google Ads conversion tracking. Android reads
  // google-services.json; iOS reads GoogleService-Info.plist from the app
  // bundle (it has to be in the Runner target's Copy Bundle Resources, or
  // this throws and analytics stays off). The try/catch remains so a build
  // that lost that file still launches.
  try {
    await Firebase.initializeApp();
    await AnalyticsService.instance.init();
  } catch (_) {
    // No Firebase config, or the native SDK refused it: run without analytics.
  }

  if (Env.hasSupabase) {
    await Supabase.initialize(
      url: Env.supabaseUrl,
      anonKey: Env.supabaseAnonKey,
    );
    // Before any screen can ask whether this person may hear a paid session.
    // Storage RLS answers that for a uid, and a guest has to have one to be
    // able to buy at all — see AuthService.ensureSession.
    await AuthService(Supabase.instance.client).ensureSession();
  }

  // Local reminders. Initialising does not ask for permission; that waits
  // until the person opts in after a session or a trial.
  await NotificationService.instance.init();

  // Claiming the OS media session is async and has to finish before any
  // screen can ask for the player, so it happens here rather than lazily.
  final audioHandler = await initAudioHandler();

  runApp(
    ProviderScope(
      overrides: [audioHandlerProvider.overrideWithValue(audioHandler)],
      child: const DivineHealingApp(),
    ),
  );
}

class DivineHealingApp extends StatelessWidget {
  const DivineHealingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Divine Awakening',
      theme: buildDivineHealingTheme(),
      routerConfig: buildRouter(),
      debugShowCheckedModeBanner: false,
    );
  }
}
