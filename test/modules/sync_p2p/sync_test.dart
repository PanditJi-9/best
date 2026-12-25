import 'package:best_app/app/l10n/app_localizations.dart';
import 'package:best_app/core/providers/app_providers.dart';
import 'package:best_app/core/storage/sqflite_library_repository.dart';
import 'package:best_app/modules/sync_p2p/sync_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('SyncP2pScreen renders real .bestbak and WebDAV controls', (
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
          home: SyncP2pScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Export .bestbak'), findsOneWidget);
    expect(find.text('Import & Restore'), findsOneWidget);
    expect(find.text('Push'), findsOneWidget);
    expect(find.text('Pull'), findsOneWidget);
  });
}
