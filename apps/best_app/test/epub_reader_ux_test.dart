import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:best_app/src/l10n/generated/app_localizations.dart';
import 'package:best_app/src/native/best_rust_bridge.dart';
import 'package:best_app/src/providers.dart';
import 'package:best_app/src/screens/cbz_reader_screen.dart';
import 'package:best_app/src/screens/epub_reader_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const List<int> _onePixelPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41,
  0x54, 0x78, 0xDA, 0x63, 0xFC, 0xCF, 0xC0, 0x50,
  0x0F, 0x00, 0x04, 0x85, 0x01, 0x80, 0x84, 0xA9,
  0x8C, 0x21, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
  0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

RustEpubVolume _sampleVolume() => const RustEpubVolume(
  title: 'Test Book',
  author: 'Writer',
  language: 'ar',
  isRtl: true,
  chapters: <RustEpubChapter>[
    RustEpubChapter(
      id: 'c1',
      title: 'الفصل الأول',
      paragraphs: <String>[
        'مَرْحَبًا بِكَ فِي الكِتَابِ',
        'A quiet opening paragraph.',
      ],
    ),
    RustEpubChapter(
      id: 'c2',
      title: 'Chapter Two',
      paragraphs: <String>[
        'The hidden treasure waits in this chapter.',
      ],
    ),
  ],
);

Uint8List _storedZip(
  Map<String, List<int>> files, {
  Set<String> deflated = const <String>{},
}) {
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  var offset = 0;
  for (final MapEntry<String, List<int>> entry in files.entries) {
    final name = utf8.encode(entry.key);
    final raw = entry.value;
    final bool useDeflate = deflated.contains(entry.key);
    final data = useDeflate
        ? ZLibEncoder(raw: true).convert(raw)
        : raw;
    final method = useDeflate ? 8 : 0;
    final local = ByteData(30);
    local.setUint32(0, 0x04034b50, Endian.little);
    local.setUint16(4, 20, Endian.little);
    local.setUint16(6, 0x800, Endian.little);
    local.setUint16(8, method, Endian.little);
    local.setUint32(18, data.length, Endian.little);
    local.setUint32(22, raw.length, Endian.little);
    local.setUint16(26, name.length, Endian.little);
    out.add(local.buffer.asUint8List());
    out.add(name);
    out.add(data);

    final cd = ByteData(46);
    cd.setUint32(0, 0x02014b50, Endian.little);
    cd.setUint16(4, 20, Endian.little);
    cd.setUint16(6, 20, Endian.little);
    cd.setUint16(8, 0x800, Endian.little);
    cd.setUint16(10, method, Endian.little);
    cd.setUint32(20, data.length, Endian.little);
    cd.setUint32(24, raw.length, Endian.little);
    cd.setUint16(28, name.length, Endian.little);
    cd.setUint32(42, offset, Endian.little);
    central.add(cd.buffer.asUint8List());
    central.add(name);
    offset += 30 + name.length + data.length;
  }
  final cdBytes = central.toBytes();
  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(8, files.length, Endian.little);
  eocd.setUint16(10, files.length, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, offset, Endian.little);
  final result = BytesBuilder(copy: false);
  result.add(out.toBytes());
  result.add(cdBytes);
  result.add(eocd.buffer.asUint8List());
  return result.toBytes();
}

Uint8List _sampleCbz() => _storedZip(
  <String, List<int>>{
    'page10.png': _onePixelPng,
    'page2.png': _onePixelPng,
    'page1.png': _onePixelPng,
    'ComicInfo.xml': utf8.encode('<ComicInfo><Series>Demo</Series></ComicInfo>'),
    '__MACOSX/._page1.png': <int>[1, 2, 3],
  },
  deflated: <String>{'page2.png'},
);

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  test('in-book search folds Arabic diacritics and finds English text', () {
    final volume = _sampleVolume();
    final arabic = searchEpubVolume(volume, 'مرحبا بك');
    expect(arabic, hasLength(1));
    expect(arabic.first.chapterIndex, 0);
    expect(arabic.first.paragraphIndex, 0);
    expect(arabic.first.snippet, contains('مَرْحَبًا بِكَ'));

    final english = searchEpubVolume(volume, 'TREASURE');
    expect(english, hasLength(1));
    expect(english.first.chapterIndex, 1);
    expect(english.first.snippet, contains('hidden treasure'));

    expect(searchEpubVolume(volume, '   '), isEmpty);
    expect(searchEpubVolume(volume, 'nothing here'), isEmpty);
    expect(searchEpubVolume(volume, 'a', limit: 1), hasLength(1));
  });

  testWidgets('EPUB reader searches inside the book and jumps to chapter', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(prefs)],
        child: _app(EpubReaderScreen(volume: _sampleVolume())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chapter 1 of 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('epub-prev-chapter')), findsOneWidget);
    expect(find.byKey(const ValueKey('epub-next-chapter')), findsOneWidget);
    expect(find.byKey(const ValueKey('epub-reader-options')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('epub-book-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('epub-book-search-field')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('epub-book-search-field')),
      'treasure',
    );
    await tester.pump();
    final hit = find.byKey(const ValueKey('epub-book-search-hit-0'));
    expect(hit, findsOneWidget);
    expect(find.textContaining('hidden treasure'), findsOneWidget);

    await tester.tap(hit);
    await tester.pumpAndSettle();
    expect(find.text('Chapter Two'), findsOneWidget);
    expect(find.text('Chapter 2 of 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('epub-book-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('epub-book-search-field')),
      'zzz no match',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('epub-book-search-empty')), findsOneWidget);
  });

  test('CBZ archive lists image entries naturally and reads pages', () async {
    final directory = await Directory.systemTemp.createTemp('best-cbz-unit-');
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });
    final file = File('${directory.path}/sample.cbz');
    await file.writeAsBytes(_sampleCbz());

    final archive = await CbzArchive.open(file.path);
    addTearDown(archive.close);
    expect(
      archive.pages.map((CbzZipEntry entry) => entry.name).toList(),
      <String>['page1.png', 'page2.png', 'page10.png'],
    );
    for (final entry in archive.pages) {
      expect(await archive.readEntry(entry), _onePixelPng);
    }
  });

  testWidgets('CBZ reader opens archive pages with a page counter', (
    tester,
  ) async {
    late Directory directory;
    late File file;
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('best-cbz-widget-');
      file = File('${directory.path}/sample.cbz');
      await file.writeAsBytes(_sampleCbz());
    });
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    await tester.pumpWidget(
      _app(CbzReaderScreen(filePath: file.path, title: 'Demo CBZ')),
    );
    await tester.pump();
    for (var round = 0; round < 3; round++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      });
      await tester.pump();
    }

    expect(find.text('Demo CBZ'), findsOneWidget);
    expect(find.text('Page 1 of 3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cbz-next-page')));
    await tester.pump(const Duration(milliseconds: 240));
    for (var round = 0; round < 3; round++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      });
      await tester.pump();
    }

    expect(find.text('Page 2 of 3'), findsOneWidget);
  });

  testWidgets('CBZ reader shows localized error with retry and pick another', (
    tester,
  ) async {
    late Directory directory;
    late File file;
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('best-cbz-bad-');
      file = File('${directory.path}/broken.cbz');
      await file.writeAsBytes(utf8.encode('not a zip archive at all'));
    });
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    var pickedAnother = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (BuildContext _) => CbzReaderScreen(
                      filePath: file.path,
                      title: 'Broken',
                      onPickAnother: () => pickedAnother = true,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    for (var round = 0; round < 3; round++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      });
      await tester.pump();
    }

    expect(find.text('Could not open this file.'), findsOneWidget);
    expect(find.byKey(const ValueKey('cbz-retry-open')), findsOneWidget);
    expect(find.byKey(const ValueKey('cbz-select-another')), findsOneWidget);
    expect(find.textContaining('FormatException'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('cbz-select-another')));
    await tester.pumpAndSettle();
    expect(pickedAnother, isTrue);
    expect(find.text('open'), findsOneWidget);
  });
}
