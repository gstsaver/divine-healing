import 'dart:io';
import 'dart:ui' as ui;

import 'package:divine_healing/features/journey/starter_journey_card.dart';
import 'package:divine_healing/models/content_session.dart';
import 'package:divine_healing/providers/content_providers.dart';
import 'package:divine_healing/providers/journey_providers.dart';
import 'package:divine_healing/providers/subscription_providers.dart';
import 'package:divine_healing/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_loadFonts);

  testWidgets('home card shows day 1 and progress', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          allSessionsProvider(null).overrideWith((ref) async => _catalogue()),
          journeyCompletedProvider.overrideWith((ref) async => <int>{}),
          hasFullAccessProvider.overrideWith((ref) => false),
        ],
        child: RepaintBoundary(
          key: const Key('shot'),
          child: MaterialApp(
            theme: buildDivineHealingTheme(),
            home: const Scaffold(body: StarterJourneyCard()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Your 7-day starter journey'), findsOneWidget);
    expect(find.text('Anxiety Release Short'), findsOneWidget);
    expect(find.text('Day 1 · Ease in'), findsOneWidget);
    await _shot(tester, 'starter_journey');
  });
}

List<ContentSession> _catalogue() => [
      _session(26, 'Anxiety Release Short', preview: true, minutes: 5),
      _session(15, 'Anxiety Release', preview: true, minutes: 10),
      _session(30, 'Grounding', minutes: 8),
      _session(29, 'Breath Reset', minutes: 6),
      _session(17, 'Morning Meditation', minutes: 13),
      _session(13, 'Heart Healing', minutes: 12),
      _session(27, 'Evening Calm', minutes: 7),
    ];

ContentSession _session(
  int id,
  String title, {
  bool preview = false,
  int minutes = 10,
}) {
  return ContentSession(
    id: id,
    category: 'meditation',
    title: title,
    description: '',
    contentBody: 'audio/$id.mp3',
    durationMinutes: minutes,
    isPreview: preview,
    sortOrder: 0,
  );
}

Future<void> _loadFonts() async {
  final families = {
    'Nunito': 'assets/fonts/Nunito-Variable.ttf',
    'Playfair Display': 'assets/fonts/PlayfairDisplay-Variable.ttf',
    'Inter': 'assets/fonts/Inter-Variable.ttf',
  };
  for (final entry in families.entries) {
    final loader = FontLoader(entry.key)..addFont(rootBundle.load(entry.value));
    await loader.load();
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/sdk/flutter';
  final icons = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(
          icons.readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  try {
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      final dir = Directory('/opt/cursor/artifacts');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/$name.png')
          .writeAsBytesSync(bytes.buffer.asUint8List());
    });
  } catch (_) {}
}
