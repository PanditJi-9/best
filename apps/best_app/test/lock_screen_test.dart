import 'package:best_app/src/app.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/security/biometric_client.dart';
import 'package:best_data/best_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBiometricClient implements BiometricClient {
  const _FakeBiometricClient();

  @override
  Future<bool> canAuthenticate() async => false;

  @override
  Future<bool> authenticate({
    String title = '',
    String subtitle = '',
  }) async => false;
}

void main() {
  testWidgets('lock screen shows English copy, failure state and retry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'biometric_lock_enabled': true,
    });
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(MemoryLibraryRepository()),
          preferencesProvider.overrideWithValue(preferences),
          biometricClientProvider.overrideWithValue(
            const _FakeBiometricClient(),
          ),
        ],
        child: const BestApp(),
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpAndSettle();

    expect(find.text('Best is locked'), findsOneWidget);
    expect(find.text('تطبيق Best مقفل'), findsNothing);
    expect(find.text('Could not unlock. Try again.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(
      find.text('Use your fingerprint or screen lock to reach your library.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('lock-unlock')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('lock-unlock')));
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
