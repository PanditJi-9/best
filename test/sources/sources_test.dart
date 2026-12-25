import 'package:best_app/app/l10n/app_localizations.dart';
import 'package:best_app/core/providers/app_providers.dart';
import 'package:best_app/core/storage/sqflite_library_repository.dart';
import 'package:best_app/features/sources/adapters/local_cbz_importer.dart';
import 'package:best_app/features/sources/screens/sources_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LocalCbzImporter rejects zip-slip and sorts Arabic/Latin digits', () {
    expect(LocalCbzImporter.isSafeEntryPath('../evil.jpg'), isFalse);
    expect(LocalCbzImporter.isSafeEntryPath('/etc/passwd'), isFalse);
    expect(LocalCbzImporter.isSafeEntryPath('ch1/001.jpg'), isTrue);

    final List<String> names = <String>['page10.jpg', 'page2.jpg', 'page1.jpg'];
    names.sort(LocalCbzImporter.naturalCompare);
    expect(names, <String>['page1.jpg', 'page2.jpg', 'page10.jpg']);

    final List<String> ar = <String>['صفحة ١٠.jpg', 'صفحة ٢.jpg'];
    ar.sort(LocalCbzImporter.naturalCompare);
    expect(ar, <String>['صفحة ٢.jpg', 'صفحة ١٠.jpg']);
  });

  testWidgets('SourcesScreen shows MangaDex, SAF CBZ, Suwayomi & Source Pack', (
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
          home: SourcesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MangaDex (Built-in)'), findsOneWidget);
    expect(find.text('Add Suwayomi'), findsOneWidget);
    expect(find.text('Add Source Pack'), findsOneWidget);
  });
}
