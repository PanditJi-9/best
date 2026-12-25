import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/bridge/rust_bridge.dart';
import 'l10n/app_localizations.dart';
import 'shell/adaptive_shell.dart';
import 'theme/app_themes.dart';

class BestApp extends ConsumerWidget {
  const BestApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BestThemePreset preset = ref.watch(themePresetProvider);
    final Locale locale = ref.watch(localeProvider);
    final Color adaptiveSeed = ref.watch(adaptiveSeedColorProvider);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Best',
      locale: locale,
      supportedLocales: const <Locale>[Locale('ar'), Locale('en')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildBestTheme(preset, locale: locale, adaptiveSeed: adaptiveSeed),
      home: const AdaptiveShell(),
    );
  }
}
