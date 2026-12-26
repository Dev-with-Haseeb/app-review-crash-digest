/// Golden renders double as demo screenshots (headless Chrome is not
/// available in every environment). Regenerate with:
///   flutter test --update-goldens test/golden_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:digest_app/core/theme.dart';
import 'package:digest_app/features/digest/data/digest_repository.dart';
import 'package:digest_app/features/digest/domain/digest.dart';
import 'package:digest_app/features/digest/presentation/digest_controller.dart';
import 'package:digest_app/features/digest/presentation/digest_screen.dart';
import 'package:digest_app/features/digest/presentation/issue_detail_screen.dart';
import 'package:digest_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// flutter_test renders with a blocky test font by default; load real
/// Roboto so goldens double as readable demo screenshots.
Future<void> loadRoboto() async {
  final loader = FontLoader('Roboto');
  for (final file in [
    'Roboto-Regular.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Italic.ttf',
    'Roboto-Medium.ttf',
  ]) {
    final bytes = File('test/fonts/$file').readAsBytesSync();
    loader.addFont(Future.value(bytes.buffer.asByteData()));
  }
  await loader.load();
  final icons = FontLoader('MaterialIcons');
  final bytes = File('test/fonts/MaterialIcons-Regular.otf').readAsBytesSync();
  icons.addFont(Future.value(bytes.buffer.asByteData()));
  await icons.load();
}

/// The bundled sample carries the full v1.1 contract fields (labelled
/// demo), so banners, trends charts and issue reviews all render.
Digest sampleDigest() {
  final raw = File('assets/digest_sample.json').readAsStringSync();
  return Digest.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
}

class SampleRepository extends DigestRepository {
  @override
  Future<Digest> fetchLatest() async => sampleDigest();

  @override
  Future<Digest> regenerate() async => sampleDigest();

  @override
  Future<List<Digest>> fetchHistory() async => [sampleDigest()];
}

class _DarkThemeModeNotifier extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.dark;
}

Widget app({bool dark = false}) => ProviderScope(
      overrides: [
        digestRepositoryProvider.overrideWithValue(SampleRepository()),
        if (dark) themeModeProvider.overrideWith(_DarkThemeModeNotifier.new),
      ],
      child: const DigestApp(fontFamily: 'Roboto'),
    );

void main() {
  setUpAll(loadRoboto);

  testWidgets('golden: digest top (desktop)', (tester) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(DigestScreen),
      matchesGoldenFile('goldens/app_digest_top.png'),
    );
  });

  testWidgets('golden: digest issues (desktop, scrolled)', (tester) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -1900));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(DigestScreen),
      matchesGoldenFile('goldens/app_digest_issues.png'),
    );
  });

  testWidgets('golden: digest mobile', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(DigestScreen),
      matchesGoldenFile('goldens/app_digest_mobile.png'),
    );
  });

  testWidgets('golden: digest dark mode (desktop)', (tester) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(dark: true));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(DigestScreen),
      matchesGoldenFile('goldens/app_digest_dark.png'),
    );
  });

  testWidgets('golden: issue detail (desktop)', (tester) async {
    tester.view.physicalSize = const Size(1100, 1250);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final digest = sampleDigest();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(fontFamily: 'Roboto'),
        home: IssueDetailScreen(
          args: IssueDetailArgs(issue: digest.issues.first, digest: digest),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(IssueDetailScreen),
      matchesGoldenFile('goldens/app_issue_detail.png'),
    );
  });
}
