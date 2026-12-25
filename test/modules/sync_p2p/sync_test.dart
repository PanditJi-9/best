import 'package:best_app/app/l10n/app_localizations.dart';
import 'package:best_app/modules/sync_p2p/sync_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('syncCategoryKeys defines all 13 selectively skippable categories', () {
    expect(syncCategoryKeys.length, 13);
    expect(syncCategoryKeys.contains('api_secrets_opt_in'), isTrue);
  });

  testWidgets('SyncP2pScreen wires mTLS QR pairing, WebDAV, and .bestbak', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
        ],
        home: SyncP2pScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('mtls_qr_sync_card')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('webdav_sync_card')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('local_bestbak_card')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('mtls_start_pairing_btn')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('mtls_qr_active_panel')),
      findsOneWidget,
    );
  });
}
