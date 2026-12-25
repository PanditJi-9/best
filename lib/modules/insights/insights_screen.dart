import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/engine_interfaces.dart';

/// Real SQLite-backed Insights screen displaying actual `reading_sessions`
/// and `token_usage` recorded while reading and translating.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  double _promptRatePer1M = 0.0;
  double _completionRatePer1M = 0.0;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final LibraryRepository repo = ref.read(libraryRepositoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.isArabic ? 'الإحصاءات والتوكنات' : 'Insights & Tokens',
        ),
      ),
      body: FutureBuilder<(List<DailyReadingStat>, List<TokenUsageRecord>)>(
        future:
            Future.wait<Object>(<Future<Object>>[
              repo.getDailyStats(days: 28),
              repo.listTokenUsage(),
            ]).then(
              (List<Object> r) => (
                r[0] as List<DailyReadingStat>,
                r[1] as List<TokenUsageRecord>,
              ),
            ),
        builder:
            (
              BuildContext context,
              AsyncSnapshot<(List<DailyReadingStat>, List<TokenUsageRecord>)>
              snap,
            ) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final List<DailyReadingStat> stats = snap.data!.$1;
              final List<TokenUsageRecord> tokens = snap.data!.$2;

              final int totalSeconds = stats.fold<int>(
                0,
                (int s, DailyReadingStat d) => s + d.durationSeconds,
              );
              final int totalPages = stats.fold<int>(
                0,
                (int s, DailyReadingStat d) => s + d.pagesRead,
              );
              final int totalPrompt = tokens.fold<int>(
                0,
                (int s, TokenUsageRecord t) => s + t.promptTokens,
              );
              final int totalCompletion = tokens.fold<int>(
                0,
                (int s, TokenUsageRecord t) => s + t.completionTokens,
              );
              final double estCost =
                  (totalPrompt / 1000000.0) * _promptRatePer1M +
                  (totalCompletion / 1000000.0) * _completionRatePer1M;

              return ListView(
                padding: const EdgeInsets.all(16),
                children: <Widget>[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: <Widget>[
                          _StatTile(
                            label: l10n.isArabic ? 'دقائق القراءة' : 'Minutes',
                            value: '${(totalSeconds / 60).round()}',
                          ),
                          _StatTile(
                            label: l10n.isArabic ? 'الصفحات' : 'Pages',
                            value: '$totalPages',
                          ),
                          _StatTile(
                            label: l10n.isArabic ? 'أيام نشطة' : 'Active Days',
                            value: '${stats.length}',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.isArabic
                                ? 'خريطة نشاط آخر 28 يومًا'
                                : '28-Day Reading Activity',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          if (stats.isEmpty)
                            Text(
                              l10n.isArabic
                                  ? 'ابدأ القراءة لتظهر بياناتك الحقيقية هنا.'
                                  : 'Start reading to populate real stats here.',
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: stats
                                  .map((DailyReadingStat d) {
                                    final double intensity =
                                        (d.durationSeconds / 600.0).clamp(
                                          0.18,
                                          1.0,
                                        );
                                    return Tooltip(
                                      message:
                                          '${d.dayKey}: ${(d.durationSeconds / 60).round()}m • ${d.pagesRead}p',
                                      child: Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: intensity),
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),
                                        ),
                                      ),
                                    );
                                  })
                                  .toList(growable: false),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.isArabic
                                ? 'سجل التوكنات الفعلي (BYOK)'
                                : 'Real Token Usage Ledger',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Prompt: $totalPrompt • Completion: $totalCompletion',
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: TextField(
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Input \$/1M',
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (String v) => setState(
                                    () => _promptRatePer1M =
                                        double.tryParse(v) ?? 0.0,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Output \$/1M',
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (String v) => setState(
                                    () => _completionRatePer1M =
                                        double.tryParse(v) ?? 0.0,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_promptRatePer1M > 0 || _completionRatePer1M > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                '${l10n.isArabic ? 'التكلفة التقديرية' : 'Estimated cost'}: \$${estCost.toStringAsFixed(4)}',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Text(value, style: Theme.of(context).textTheme.headlineSmall),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
