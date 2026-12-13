import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/content_session.dart';
import '../../models/subscription_status.dart';
import '../../providers/audio_providers.dart';
import '../../providers/subscription_providers.dart';
import '../../services/engagement_store.dart';
import '../../services/purchases_service.dart';
import '../../theme.dart';
import '../billing/payment_recovery.dart';
import '../billing/payment_recovery_banner.dart';
import '../paywall/open_paywall.dart';
import '../welcome/welcome_session.dart';

/// Raised once per later launch, so someone who has already subscribed, or
/// who just dismissed it, is not asked again until the next cold start.
/// The first cold start does not raise it at all.
bool _launchPaywallShown = false;

/// Bottom-nav shell wrapping Home / Library / Profile.
/// Admin tab intentionally omitted — client manages content via Glide web admin.
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  StreamSubscription<ContentSession>? _completedSub;
  bool _recoveryVisible = false;
  bool _recoveryDismissed = false;

  static const _tabs = [
    _NavTab(
        label: 'Home',
        icon: Icons.home_outlined,
        activeIcon: Icons.home,
        path: '/'),
    _NavTab(
        label: 'Library',
        icon: Icons.book_outlined,
        activeIcon: Icons.book,
        path: '/library'),
    _NavTab(
        label: 'Profile',
        icon: Icons.person_outline,
        activeIcon: Icons.person,
        path: '/profile'),
  ];

  @override
  void initState() {
    super.initState();
    _completedSub = ref
        .read(audioHandlerProvider)
        .onSessionCompleted
        .listen(_onSessionCompleted);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final queued = WelcomeLaunch.take();
      if (queued != null && mounted) {
        // Home is already under this route, so the shell — and the
        // "first free session finished" paywall — stays mounted while the
        // preview plays. The welcome step itself never opens the paywall.
        context.push('/content/$queued?autoplay=1&source=welcome');
      }
      _maybeShowPaywall();
    });
  }

  @override
  void dispose() {
    _completedSub?.cancel();
    super.dispose();
  }

  /// A later cold start, once the subscription status is known, raises the
  /// dismissible paywall for anyone without full access. The first launch
  /// does not: the person has not heard anything yet, and a paywall over a
  /// blank home is what the uninstalls were doing. Waiting for the real
  /// answer here — rather than racing the home navigation from the splash —
  /// is what makes it reliable on slow devices.
  Future<void> _maybeShowPaywall() async {
    if (_launchPaywallShown || !PurchasesService.isAvailable) return;
    if (EngagementStore.coldStarts < 2) return;
    try {
      final status = await ref.read(subscriptionStatusProvider.future);
      if (!mounted || status.hasFullAccess) return;
      // A canceled row is either a voluntary cancel or Play account hold.
      // Hold is not its own column; RevenueCat's billing-issue date is what
      // separates them. Waiting here is only for that row, so a person who
      // has never subscribed still gets the paywall without a store round trip.
      if (status.stripeStatus == 'canceled') {
        try {
          final signal = await ref.read(billingSignalProvider.future);
          if (!mounted) return;
          if (PaymentRecovery.shouldPrompt(status: status, signal: signal)) {
            return;
          }
        } catch (_) {
          // No store answer. The paywall is still the way back in after a
          // voluntary cancel.
        }
      }
      _launchPaywallShown = true;
      if (context.mounted) {
        openPaywall(context, source: 'later_launch', returnTo: '/');
      }
    } catch (_) {
      // No status, no paywall — never block the app on this.
    }
  }

  /// The first free session finishing is the other moment the paywall is
  /// allowed to appear, including on the first launch. Completion analytics
  /// are logged by the audio handler; this listener only decides whether
  /// the paywall opens.
  Future<void> _onSessionCompleted(ContentSession session) async {
    if (!mounted || ref.read(hasFullAccessProvider) || !session.isPreview) {
      return;
    }
    final status = ref.read(subscriptionStatusProvider).valueOrNull;
    final signal = ref.read(billingSignalProvider).valueOrNull;
    if (status != null &&
        PaymentRecovery.shouldPrompt(status: status, signal: signal)) {
      return;
    }
    final first = await EngagementStore.noteFreeCompletion();
    if (!first || !mounted) return;
    if (GoRouterState.of(context).uri.path == '/paywall') return;
    final returnTo = session.category == 'shadow_work'
        ? '/shadow-work/${session.id}'
        : '/content/${session.id}';
    final fromWelcome = ref.read(audioHandlerProvider).playSource == 'welcome';
    openPaywall(
      context,
      source: fromWelcome ? 'welcome' : 'first_free_session',
      returnTo: returnTo,
    );
  }

  int _currentIndex(BuildContext context) {
    final loc = GoRouterState.of(context).uri.toString();
    if (loc.startsWith('/library')) return 1;
    if (loc.startsWith('/profile')) return 2;
    return 0;
  }

  bool get _androidDevice =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// The banner is one message for the whole process, not one per tab.
  /// `past_due` can show before RevenueCat answers. Anyone else waits for
  /// that answer, so account hold is not missed and a healthy subscriber
  /// is not flashed a banner.
  void _scheduleRecoveryBanner({
    required SubscriptionStatus? status,
    required StoreBillingSignal? signal,
    required bool signalReady,
  }) {
    if (_recoveryVisible ||
        _recoveryDismissed ||
        PaymentRecoveryPrompt.bannerShownThisSession) {
      return;
    }
    if (status == null) return;
    if (!status.isPastDue && !signalReady) return;
    if (!PaymentRecovery.shouldPrompt(status: status, signal: signal)) return;
    PaymentRecoveryPrompt.bannerShownThisSession = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _recoveryDismissed) return;
      setState(() => _recoveryVisible = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final idx = _currentIndex(context);
    final status = ref.watch(subscriptionStatusProvider).valueOrNull;
    final signalAsync = ref.watch(billingSignalProvider);
    final signal = signalAsync.valueOrNull;
    _scheduleRecoveryBanner(
      status: status,
      signal: signal,
      signalReady: signalAsync.hasValue || signalAsync.hasError,
    );
    final recovery = status == null
        ? null
        : PaymentRecovery.messageFor(
            status: status,
            signal: signal,
            androidDevice: _androidDevice,
            web: kIsWeb,
          );
    final showBanner =
        _recoveryVisible && !_recoveryDismissed && recovery != null;
    final reason = status == null
        ? 'billing_issue'
        : PaymentRecovery.reason(status: status, signal: signal);

    return Scaffold(
      body: Column(
        children: [
          if (showBanner)
            PaymentRecoveryBanner(
              message: recovery,
              reason: reason,
              onDismiss: () => setState(() {
                _recoveryDismissed = true;
                _recoveryVisible = false;
              }),
              onOpenFailed: () {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Could not open the payment page. Please try again.',
                    ),
                  ),
                );
              },
            ),
          Expanded(
            child: showBanner
                ? MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: widget.child,
                  )
                : widget.child,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: idx,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: DHColors.sageMist,
        height: 60,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) => context.go(_tabs[i].path),
        destinations: [
          for (final t in _tabs)
            NavigationDestination(
              icon: Icon(t.icon, color: DHColors.mossGreen, size: 22),
              selectedIcon:
                  Icon(t.activeIcon, color: DHColors.forestGreen, size: 22),
              label: t.label,
            ),
        ],
      ),
    );
  }
}

class _NavTab {
  const _NavTab({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.path,
  });
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String path;
}
