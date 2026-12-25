import 'package:best_app/app/l10n/app_localizations.dart';
import 'package:best_app/core/providers/app_providers.dart';
import 'package:best_app/core/storage/sqflite_library_repository.dart';
import 'package:best_app/features/library/library_screen.dart';
import 'package:best_app/features/settings/settings_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('LibraryScreen shows real empty state without fake items', (
    WidgetTester tester,
  ) async {
    final InMemoryLibraryRepository repo = InMemoryLibraryRepository();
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
          home: Scaffold(body: LibraryScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your library is empty'), findsOneWidget);
    expect(find.text('Browse MangaDex'), findsOneWidget);
    expect(find.text('Import CBZ/ZIP'), findsOneWidget);
  });

  testWidgets('SettingsHubScreen renders wired real rows', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          libraryRepositoryProvider.overrideWithValue(
            InMemoryLibraryRepository(),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
          ],
          home: Scaffold(body: SettingsHubScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('settings_row_reading')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('settings_row_translation')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('settings_row_models')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('settings_row_sources')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('settings_row_sync')),
      findsOneWidget,
    );
  });
}
