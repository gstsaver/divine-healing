import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/analytics_service.dart';
import '../../theme.dart';
import 'payment_recovery.dart';

/// Surfaces that log `payment_recovery_shown` / `payment_recovery_tapped`.
class RecoverySurface {
  RecoverySurface._();

  static const banner = 'banner';
  static const profile = 'profile';
  static const paywall = 'paywall';
}

/// Once per process for the banner, and once per surface for the analytics
/// event. A rebuild of Profile must not count as another impression. The
/// next cold start constructs a new process, which is the next session.
class PaymentRecoveryPrompt {
  PaymentRecoveryPrompt._();

  static bool bannerShownThisSession = false;
  static final Set<String> _shownSurfaces = {};

  /// False when this surface was already recorded in this process.
  static bool recordShown({required String surface, required String reason}) {
    if (!_shownSurfaces.add(surface)) return false;
    AnalyticsService.instance.logPaymentRecoveryShown(
      surface: surface,
      reason: reason,
    );
    return true;
  }

  static void recordTapped({required String surface, required String target}) {
    AnalyticsService.instance.logPaymentRecoveryTapped(
      surface: surface,
      target: target,
    );
  }

  static void reset() {
    bannerShownThisSession = false;
    _shownSurfaces.clear();
  }
}

/// Opens the store page or the support email and records the tap.
///
/// False when the platform refused the link. The caller can say so; the
/// analytics event has already been sent, because the tap happened.
Future<bool> openPaymentRecovery({
  required RecoveryDestination destination,
  required String surface,
}) async {
  PaymentRecoveryPrompt.recordTapped(
    surface: surface,
    target: destination.target.analyticsValue,
  );
  try {
    return await launchUrl(
      destination.uri,
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}

/// Logs one impression for [surface] the first time this session, then
/// shows [child]. Profile and the paywall use it around their own layout.
class PaymentRecoveryScope extends StatefulWidget {
  const PaymentRecoveryScope({
    super.key,
    required this.surface,
    required this.reason,
    required this.child,
  });

  final String surface;
  final String reason;
  final Widget child;

  @override
  State<PaymentRecoveryScope> createState() => _PaymentRecoveryScopeState();
}

class _PaymentRecoveryScopeState extends State<PaymentRecoveryScope> {
  @override
  void initState() {
    super.initState();
    PaymentRecoveryPrompt.recordShown(
      surface: widget.surface,
      reason: widget.reason,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The shell banner. It sits above the tab, does not cover it, and stays
/// until the person dismisses it or opens the payment page. It is shown at
/// most once per process.
class PaymentRecoveryBanner extends StatefulWidget {
  const PaymentRecoveryBanner({
    super.key,
    required this.message,
    required this.reason,
    required this.onDismiss,
    required this.onOpenFailed,
  });

  final RecoveryMessage message;
  final String reason;
  final VoidCallback onDismiss;
  final VoidCallback onOpenFailed;

  @override
  State<PaymentRecoveryBanner> createState() => _PaymentRecoveryBannerState();
}

class _PaymentRecoveryBannerState extends State<PaymentRecoveryBanner> {
  @override
  void initState() {
    super.initState();
    PaymentRecoveryPrompt.recordShown(
      surface: RecoverySurface.banner,
      reason: widget.reason,
    );
  }

  Future<void> _open() async {
    final opened = await openPaymentRecovery(
      destination: widget.message.destination,
      surface: RecoverySurface.banner,
    );
    if (!opened) widget.onOpenFailed();
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    return Material(
      color: Colors.white,
      elevation: 1,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Icons.credit_card_outlined,
                        color: DHColors.strawberryBlush, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      message.title,
                      style: DHTypography.heading(size: 18),
                    ),
                  ),
                  IconButton(
                    key: const Key('payment-recovery-dismiss'),
                    tooltip: 'Not now',
                    onPressed: widget.onDismiss,
                    icon: const Icon(Icons.close, color: DHColors.forestGreen),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 32, right: 8),
                child: Text(
                  message.body,
                  style: DHTypography.body(size: 14, height: 1.4),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: widget.onDismiss,
                      child: Text(
                        'Not now',
                        style: DHTypography.body(
                          size: 14,
                          color: DHColors.secondary,
                        ),
                      ),
                    ),
                    ElevatedButton(
                      key: const Key('payment-recovery-update'),
                      onPressed: _open,
                      child: Text(message.buttonLabel),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen version used when someone opens the paywall while a payment
/// is already failing. A trial pitch would be the wrong ask.
class PaymentRecoveryScreen extends StatelessWidget {
  const PaymentRecoveryScreen({
    super.key,
    required this.message,
    required this.reason,
    required this.onClose,
  });

  final RecoveryMessage message;
  final String reason;
  final VoidCallback onClose;

  Future<void> _open(BuildContext context) async {
    final opened = await openPaymentRecovery(
      destination: message.destination,
      surface: RecoverySurface.paywall,
    );
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the payment page. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PaymentRecoveryScope(
      surface: RecoverySurface.paywall,
      reason: reason,
      child: Scaffold(
        backgroundColor: DHColors.sageMist,
        body: SafeArea(
          child: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.fromLTRB(20, 64, 20, 28),
                children: [
                  const Icon(Icons.credit_card_outlined,
                      color: DHColors.strawberryBlush, size: 36),
                  const SizedBox(height: 16),
                  Text(
                    message.title,
                    style: DHTypography.heading(size: 26),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    message.body,
                    style: DHTypography.body(size: 16, height: 1.45),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      key: const Key('payment-recovery-update'),
                      onPressed: () => _open(context),
                      child: Text(message.buttonLabel),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    key: const Key('payment-recovery-dismiss'),
                    onPressed: onClose,
                    child: Text(
                      'Not now',
                      style: DHTypography.body(
                        size: 14,
                        color: DHColors.secondary,
                      ),
                    ),
                  ),
                ],
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  tooltip: 'Close',
                  onPressed: onClose,
                  icon: const Icon(Icons.close, color: DHColors.forestGreen),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Profile card for someone who has already lost access (account hold).
/// While access continues, Profile keeps the subscription card and only
/// changes its wording.
class PaymentRecoveryCard extends StatelessWidget {
  const PaymentRecoveryCard({
    super.key,
    required this.message,
    required this.onUpdate,
  });

  final RecoveryMessage message;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(DHRadius.card),
        border:
            Border.all(color: DHColors.strawberryBlush.withValues(alpha: 0.7)),
        boxShadow: DHShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.credit_card_outlined,
                  color: DHColors.strawberryBlush, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child:
                    Text(message.title, style: DHTypography.heading(size: 16)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(message.body, style: DHTypography.body(size: 14, height: 1.4)),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const Key('payment-recovery-update'),
              onPressed: onUpdate,
              child: Text(message.buttonLabel),
            ),
          ),
        ],
      ),
    );
  }
}
