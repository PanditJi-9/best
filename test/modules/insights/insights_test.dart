import 'package:best_app/app/l10n/app_localizations.dart';
import 'package:best_app/core/providers/app_providers.dart';
import 'package:best_app/core/services/engine_interfaces.dart';
import 'package:best_app/core/storage/sqflite_library_repository.dart';
import 'package:best_app/modules/insights/insights_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('InsightsScreen renders real SQLite sessions and tokens', (
    WidgetTester tester,
  ) async {
    final InMemoryLibraryRepository repo = InMemoryLibraryRepository();
    await repo.recordReadingSession(
      seriesId: 's1',
      chapterId: 'ch1',
      durationSeconds: 300,
      pagesRead: 18,
      endedAt: DateTime.utc(2026, 12, 25),
    );
    await repo.recordTokenUsage(
      const TokenUsageRecord(
        provider: 'deepseek',
        model: 'deepseek-chat',
        promptTokens: 1200,
        completionTokens: 450,
        recordedAtMs: 1700000000000,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          libraryRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
          ],
          home: InsightsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('5'), findsOneWidget); // 300s = 5 min
    expect(find.text('18'), findsOneWidget);
    expect(find.textContaining('Prompt: 1200'), findsOneWidget);
  });
}
