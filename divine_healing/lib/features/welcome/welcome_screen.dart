import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/content_session.dart';
import '../../providers/content_providers.dart';
import '../../services/analytics_service.dart';
import '../../services/engagement_store.dart';
import '../../theme.dart';
import 'welcome_session.dart';

/// First launch only. One calm step: start a free preview, or go home.
///
/// This does not open the paywall. The paywall stays where it was — a later
/// launch, a locked tap, or the first free session actually finishing.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _busy = false;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    AnalyticsService.instance.logWelcomeShown();
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _starting = true;
    });
    ContentSession? session;
    try {
      final sessions = await ref.read(freePreviewSessionsProvider.future);
      session = pickWelcomeSession(sessions);
    } catch (_) {
      session = null;
    }
    AnalyticsService.instance.logWelcomeStart(
      contentId: session?.id.toString(),
    );
    await EngagementStore.markWelcomeSeen();
    if (!mounted) return;
    if (session != null && session.hasAudio) {
      WelcomeLaunch.queue(session.id);
    }
    context.go('/');
  }

  Future<void> _skip() async {
    if (_busy) return;
    setState(() => _busy = true);
    AnalyticsService.instance.logWelcomeSkip();
    await EngagementStore.markWelcomeSeen();
    if (!mounted) return;
    context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final preview = ref.watch(freePreviewSessionsProvider).maybeWhen(
          data: pickWelcomeSession,
          orElse: () => null,
        );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _skip();
      },
      child: Scaffold(
        backgroundColor: DHColors.sageMist,
        body: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.3),
              radius: 1.1,
              colors: [Colors.white, DHColors.sageMist],
              stops: [0.0, 1.0],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 20),
              child: Column(
                children: [
                  const Spacer(),
                  Image.asset(
                    'assets/logo/client_logo.png',
                    width: 148,
                    height: 148,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Welcome',
                    style: DHTypography.heading(size: 36, weight: FontWeight.w600),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'A free session is ready when you are. '
                    'No account, and you can stop whenever you like.',
                    style: DHTypography.body(size: 16, color: DHColors.secondary),
                    textAlign: TextAlign.center,
                  ),
                  if (preview != null) ...[
                    const SizedBox(height: 18),
                    Text(
                      _sessionLine(preview),
                      style: DHTypography.caption(color: DHColors.forestGreen),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _busy ? null : _start,
                      child: _starting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Start your free session'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: _busy ? null : _skip,
                    child: Text(
                      'Skip',
                      style: DHTypography.body(size: 15, color: DHColors.secondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _sessionLine(ContentSession session) {
    if (session.durationMinutes > 0) {
      return '${session.title} · ${session.durationMinutes} min';
    }
    return session.title;
  }
}
