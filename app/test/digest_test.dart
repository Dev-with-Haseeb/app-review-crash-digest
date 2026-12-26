import 'dart:convert';

import 'package:digest_app/features/digest/data/digest_repository.dart';
import 'package:digest_app/features/digest/domain/digest.dart';
import 'package:digest_app/features/digest/domain/digest_logic.dart';
import 'package:digest_app/features/digest/presentation/digest_controller.dart';
import 'package:digest_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;

Digest fakeDigest() => const Digest(
      reportDate: '2026-12-20',
      appName: 'PulseFit (fictional demo app)',
      demoData: true,
      headline: 'Login crashes are the #1 issue.',
      summary: 'Analysed 52 reviews and 683 crash events.',
      newReviews: 12,
      newCrashEvents: 489,
      averageRating: 2.6,
      ratingTrend: 'dropping since the latest release',
      totalReviews: 52,
      ratingDistribution: {1: 18, 2: 9, 3: 8, 4: 9, 5: 8},
      trendPoints: [
        TrendPoint(date: '2026-12-19', avgRating: 2.3, count: 12),
        TrendPoint(date: '2026-12-20', avgRating: 2.2, count: 12),
      ],
      volumeBars: [
        VolumeBar(date: '2026-12-19', reviews: 12, crashEvents: 72),
        VolumeBar(date: '2026-12-20', reviews: 12, crashEvents: 489),
      ],
      issues: [
        IssueGroup(
          key: 'login-crash',
          title: 'Login crashes after the 4.2 update',
          severity: 'critical',
          reviewCount: 7,
          crashEvents: 324,
          exampleQuote: '"Crashes every time I tap Login." — Marcus T., 1/5',
          suggestedAction: 'Hotfix the null check in signIn.',
          platforms: ['android', 'ios'],
          firstSeenVersion: '4.2.0',
          reviews: [
            IssueReview(
              id: 'r1',
              rating: 1,
              title: 'Crashes on login',
              body: 'Crashes every time I tap Login.',
              author: 'Marcus T.',
              date: '2026-12-20',
              platform: 'android',
              appVersion: '4.2.0',
            ),
          ],
        ),
        IssueGroup(
          key: 'ui-polish',
          title: 'UI polish: dark mode, widget, language',
          severity: 'low',
          reviewCount: 4,
          crashEvents: 0,
          exampleQuote: '"Half the UI untranslated." — Petra S., 2/5',
          suggestedAction: 'Batch small fixes.',
          platforms: ['ios'],
          firstSeenVersion: '4.1.2',
        ),
      ],
      fixOrder: ['Login crashes after the 4.2 update'],
      urgentFlags: ['Login crashes — fix before the next release.'],
      fromBundledSample: false,
    );

class FakeRepository extends DigestRepository {
  @override
  Future<Digest> fetchLatest() async => fakeDigest();

  @override
  Future<Digest> regenerate() async => fakeDigest();

  @override
  Future<List<Digest>> fetchHistory() async => [fakeDigest()];
}

Widget testApp() => ProviderScope(
      overrides: [
        digestRepositoryProvider.overrideWithValue(FakeRepository()),
      ],
      child: const DigestApp(),
    );

Map<String, dynamic> baseJson() => {
      'reportDate': '2026-12-20',
      'appName': 'PulseFit (fictional demo app)',
      'demoData': true,
      'headline': 'H',
      'summary': 'S',
      'stats': {
        'newReviews': 12,
        'newCrashEvents': 489,
        'averageRating': 2.62,
        'ratingTrend': 'dropping',
      },
      'issues': [
        {
          'key': 'login-crash',
          'title': 'Login crashes',
          'severity': 'critical',
          'reviewCount': 7,
          'crashEvents': 324,
          'exampleQuote': 'q',
          'suggestedAction': 'fix',
          'platforms': ['android'],
          'firstSeenVersion': '4.2.0',
        }
      ],
      'fixOrder': ['Login crashes'],
      'urgentFlags': ['urgent'],
    };

void main() {
  group('Digest.fromJson', () {
    test('parses legacy payload with v1.1 defaults', () {
      final digest = Digest.fromJson(baseJson());
      expect(digest.newCrashEvents, 489);
      expect(digest.issues.single.severity, 'critical');
      // Defaults derived from demoData flag.
      expect(digest.dataSource.mode, 'demo');
      expect(digest.dataSource.isDemo, isTrue);
      expect(digest.dataSource.crashData, 'demo');
      expect(digest.dataSource.appName, 'PulseFit (fictional demo app)');
      expect(digest.summarizerLabel, 'Rule-based summary');
      expect(digest.totalReviews, 12); // falls back to newReviews
      expect(digest.ratingDistribution, {1: 0, 2: 0, 3: 0, 4: 0, 5: 0});
      expect(digest.trendPoints, isEmpty);
      expect(digest.volumeBars, isEmpty);
      expect(digest.issues.single.reviews, isEmpty);
    });

    test('parses full v1.1 contract (real mode)', () {
      final json = baseJson()
        ..['demoData'] = false
        ..['dataSource'] = {
          'mode': 'real',
          'label': 'Real public reviews',
          'appName': 'Example App',
          'store': 'Apple App Store',
          'appId': '123456789',
          'country': 'us',
          'fetchedAt': '2026-12-20T09:30:00Z',
          'crashData': 'none',
        }
        ..['summarizerLabel'] = 'AI summary (test-model)'
        ..['trendPoints'] = [
          {'date': '2026-12-19', 'avgRating': 3.4, 'count': 9},
          {'date': '2026-12-20', 'avgRating': 3.1, 'count': 12},
        ]
        ..['volumeBars'] = [
          {'date': '2026-12-19', 'reviews': 9, 'crashEvents': 0},
          {'date': '2026-12-20', 'reviews': 12, 'crashEvents': 0},
        ];
      (json['stats'] as Map)['totalReviews'] = 240;
      (json['stats'] as Map)['ratingDistribution'] = {
        '1': 40,
        '2': 20,
        '3': 30,
        '4': 60,
        '5': 90,
      };
      ((json['issues'] as List).single as Map)['reviews'] = [
        {
          'id': 'abc',
          'rating': 1,
          'title': 'Broken',
          'body': 'It crashes.',
          'author': 'Sam',
          'date': '2026-12-20',
          'platform': 'ios',
          'appVersion': '5.0.1',
        },
      ];

      final digest = Digest.fromJson(json);
      expect(digest.isRealData, isTrue);
      expect(digest.dataSource.store, 'Apple App Store');
      expect(digest.dataSource.appId, '123456789');
      expect(digest.dataSource.country, 'us');
      expect(digest.dataSource.fetchedDate, '2026-12-20');
      expect(digest.dataSource.hasCrashData, isFalse);
      expect(digest.summarizerLabel, 'AI summary (test-model)');
      expect(digest.totalReviews, 240);
      expect(digest.ratingDistribution[5], 90);
      expect(digest.trendPoints.length, 2);
      expect(digest.trendPoints.last.avgRating, 3.1);
      expect(digest.volumeBars.first.reviews, 9);
      final review = digest.issues.single.reviews.single;
      expect(review.author, 'Sam');
      expect(review.rating, 1);
      expect(review.appVersion, '5.0.1');
    });

    test('caps issue reviews at 20 and clamps ratings', () {
      final json = baseJson();
      ((json['issues'] as List).single as Map)['reviews'] = [
        for (var i = 0; i < 25; i++) {'id': '$i', 'rating': 9, 'body': 'b$i'},
      ];
      final digest = Digest.fromJson(json);
      expect(digest.issues.single.reviews.length, 20);
      expect(digest.issues.single.reviews.first.rating, 5);
      expect(digest.issues.single.reviews.first.author, 'Anonymous');
    });
  });

  group('filterIssues', () {
    final issues = fakeDigest().issues;

    test('all/all returns everything', () {
      expect(filterIssues(issues).length, 2);
    });

    test('filters by severity', () {
      final result = filterIssues(issues, severity: 'low');
      expect(result.single.key, 'ui-polish');
      expect(filterIssues(issues, severity: 'high'), isEmpty);
    });

    test('filters by platform case-insensitively', () {
      expect(
          filterIssues(issues, platform: 'Android').single.key, 'login-crash');
      expect(filterIssues(issues, platform: 'ios').length, 2);
    });

    test('combines severity and platform', () {
      expect(
        filterIssues(issues, severity: 'critical', platform: 'ios').single.key,
        'login-crash',
      );
      expect(
        filterIssues(issues, severity: 'low', platform: 'android'),
        isEmpty,
      );
    });

    test('platforms and counts for chips', () {
      expect(platformsPresent(issues), ['android', 'ios']);
      expect(severityCounts(issues)['critical'], 1);
      expect(severityCounts(issues)['medium'], 0);
      expect(platformCounts(issues), {'android': 1, 'ios': 2});
    });
  });

  group('buildPlainTextReport', () {
    test('carries labels, issues and fix order, no star glyph', () {
      final report = buildPlainTextReport(fakeDigest());
      expect(report, contains('PulseFit (fictional demo app)'));
      expect(report, contains('2026-12-20'));
      expect(report, contains('Login crashes are the #1 issue.'));
      expect(report, contains('Data source: Demo data (demo)'));
      expect(report, contains('Summarizer: Rule-based summary'));
      expect(report, contains('[CRITICAL] Login crashes'));
      expect(report, contains('7 reviews, 324 crash events'));
      expect(report, contains('Suggested fix order:'));
      expect(report, contains('2.6/5'));
      expect(report.contains('\u2605'), isFalse);
    });
  });

  group('DigestRepository', () {
    test('fetchHistory parses {count, digests}', () async {
      final repo = DigestRepository(
        baseUrl: 'http://test',
        client: http_testing.MockClient((request) async {
          expect(request.url.path, '/digest/history');
          return http.Response(
            jsonEncode({
              'count': 1,
              'digests': [baseJson()],
            }),
            200,
          );
        }),
      );
      final history = await repo.fetchHistory();
      expect(history.length, 1);
      expect(history.single.appName, 'PulseFit (fictional demo app)');
    });

    test('fetchHistory returns empty when backend errors', () async {
      final repo = DigestRepository(
        baseUrl: 'http://test',
        client: http_testing.MockClient(
          (_) async => http.Response('nope', 500),
        ),
      );
      expect(await repo.fetchHistory(), isEmpty);
    });

    test('regenerate sends x-api-key only when configured', () async {
      String? seenKey;
      final client = http_testing.MockClient((request) async {
        seenKey = request.headers['x-api-key'];
        return http.Response(jsonEncode(baseJson()), 200);
      });

      await DigestRepository(
        baseUrl: 'http://test',
        client: client,
        apiKey: 'secret-key',
      ).regenerate();
      expect(seenKey, 'secret-key');

      seenKey = 'unset';
      await DigestRepository(
        baseUrl: 'http://test',
        client: client,
        apiKey: '',
      ).regenerate();
      expect(seenKey, isNull);
    });
  });

  testWidgets('DigestScreen shows headline, banner, trends and issues',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    expect(find.text('App Review & Crash Digest'), findsOneWidget);
    expect(find.textContaining('DAILY APP DIGEST'), findsOneWidget);
    expect(
        find.textContaining('Login crashes are the #1 issue'), findsOneWidget);
    expect(find.textContaining('Demo data:'), findsOneWidget);
    expect(find.text('Rule-based summary'), findsOneWidget);
    expect(find.text('NEEDS ATTENTION TODAY'), findsOneWidget);
    // No extended FAB covering content any more.
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byTooltip('Regenerate digest'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Trends'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Average rating by day'), findsOneWidget);
    expect(find.text('Daily volume'), findsOneWidget);
    expect(find.text('Rating distribution'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.textContaining('1. Login crashes after the 4.2 update'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('CRITICAL'), findsOneWidget);
    expect(find.text('Critical (1)'), findsOneWidget);
    expect(find.text('Android (1)'), findsOneWidget);
  });

  testWidgets('severity filter hides non-matching issues', (tester) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Low (1)'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Low (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Low (1)'));
    await tester.pumpAndSettle();

    expect(find.textContaining('UI polish'), findsWidgets);
    expect(
      find.textContaining('1. Login crashes after the 4.2 update'),
      findsNothing,
    );

    // A combination with no matches shows the empty state.
    await tester.ensureVisible(find.text('Android (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Android (1)'));
    await tester.pumpAndSettle();
    expect(find.text('No issues match these filters.'), findsOneWidget);
    await tester.ensureVisible(find.text('Clear filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('No issues match these filters.'), findsNothing);
  });

  testWidgets('tapping an issue opens detail with its reviews', (tester) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('1. Login crashes after the 4.2 update'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(
      find.textContaining('1. Login crashes after the 4.2 update'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Issue detail'), findsOneWidget);
    expect(find.text('Suggested action'), findsOneWidget);
    expect(find.text('Hotfix the null check in signIn.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Reviews (1)'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Crashes on login'), findsOneWidget);
    expect(find.textContaining('Marcus T.'), findsWidgets);
    expect(find.byIcon(Icons.star_border), findsWidgets);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('App Review & Crash Digest'), findsOneWidget);
  });

  testWidgets('history lists digests and tapping returns to digest',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Digest history'));
    await tester.pumpAndSettle();
    expect(find.text('Digest history'), findsOneWidget);
    expect(find.text('2026-12-20'), findsOneWidget);
    expect(find.text('DEMO'), findsOneWidget);

    await tester.tap(find.text('2026-12-20'));
    await tester.pumpAndSettle();
    expect(find.text('App Review & Crash Digest'), findsOneWidget);
    expect(
        find.textContaining('Login crashes are the #1 issue'), findsOneWidget);
  });

  testWidgets('copy action puts report on clipboard and confirms',
      (tester) async {
    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardText = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Copy report'));
    await tester.pumpAndSettle();

    expect(clipboardText, contains('Data source: Demo data (demo)'));
    expect(find.text('Report copied to clipboard'), findsOneWidget);
  });

  testWidgets('dark mode toggle switches theme brightness', (tester) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    Brightness brightnessOf() => Theme.of(
          tester.element(find.text('App Review & Crash Digest')),
        ).brightness;
    expect(brightnessOf(), Brightness.light);

    await tester.tap(find.byTooltip('Dark mode'));
    await tester.pumpAndSettle();
    expect(brightnessOf(), Brightness.dark);
    expect(find.byTooltip('Light mode'), findsOneWidget);
  });
}
