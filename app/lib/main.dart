import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'features/digest/presentation/digest_screen.dart';
import 'features/digest/presentation/history_screen.dart';
import 'features/digest/presentation/issue_detail_screen.dart';

void main() {
  runApp(const ProviderScope(child: DigestApp()));
}

class DigestApp extends ConsumerWidget {
  const DigestApp({super.key, this.fontFamily});

  /// Golden tests pass 'Roboto' (loaded from test/fonts) so renders
  /// double as demo screenshots; production uses the platform default.
  final String? fontFamily;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'App Review & Crash Digest',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(
        brightness: Brightness.light,
        fontFamily: fontFamily,
      ),
      darkTheme: buildTheme(
        brightness: Brightness.dark,
        fontFamily: fontFamily,
      ),
      themeMode: themeMode,
      initialRoute: '/',
      // Named routes via onGenerateRoute: go_router is not among the
      // vendored offline dependencies, and three routes don't justify
      // adding one. '/' digest, '/issue' detail (IssueDetailArgs),
      // '/history' past digests.
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case '/issue':
            final args = settings.arguments;
            if (args is IssueDetailArgs) {
              return MaterialPageRoute(
                settings: settings,
                builder: (_) => IssueDetailScreen(args: args),
              );
            }
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const DigestScreen(),
            );
          case '/history':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const HistoryScreen(),
            );
          case '/':
          default:
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const DigestScreen(),
            );
        }
      },
    );
  }
}
