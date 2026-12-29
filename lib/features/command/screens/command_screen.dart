import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/reports/analytics_repository.dart';
import '../../../core/supabase_log_date.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/cyber_panel.dart';

typedef _Summary = ({
  int taken,
  int total,
  double calories,
  num? target,
  Map<String, dynamic>? checkIn,
  List<num?> pulseTrend,
  DateTime? nextIntake,
});

class CommandScreen extends StatefulWidget {
  const CommandScreen({
    super.key,
    required this.isActive,
    required this.onFuel,
    required this.onIntake,
    required this.onVitals,
    required this.onReports,
  });

  final bool isActive;
  final VoidCallback onFuel;
  final VoidCallback onIntake;
  final VoidCallback onVitals;
  final VoidCallback onReports;

  @override
  State<CommandScreen> createState() => _CommandScreenState();
}

class _CommandScreenState extends State<CommandScreen>
    with WidgetsBindingObserver {
  Future<_Summary>? _summary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive) _summary = _load();
  }

  @override
  void didUpdateWidget(covariant CommandScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) _summary = _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isActive) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    final future = _load();
    setState(() => _summary = future);
    try {
      await future;
    } catch (_) {
      /* FutureBuilder displays the error. */
    }
  }

  static bool _taken(dynamic value) =>
      value == true ||
      value == 1 ||
      ['true', 't', '1', 'yes'].contains(value.toString().toLowerCase());

  Future<_Summary> _load() async {
    final client = Supabase.instance.client;
    final uid = client.auth.currentUser?.id;
    if (uid == null) throw StateError('Not signed in');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = DateTime(today.year, today.month, today.day - 6);
    final bounds = supabaseLocalDayUtcBounds(today);
    final week = supabaseLocalDayUtcBounds(start, today);
    final fuelTask = AnalyticsRepository(
      client,
    ).fetchFuelSeries(rangeStart: today, rangeEnd: today);
    final targetTask = client
        .from('user_targets')
        .select('calories_target')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    final suppTask = client
        .from('daily_logs')
        .select('id,is_taken,scheduled_at,supplement_id')
        .eq('user_id', uid)
        .gte('created_at', bounds.gte)
        .lt('created_at', bounds.lt);
    // Same calendar selection as the existing intake screen, deduplicated.
    final medCreatedTask = client
        .from('medication_logs')
        .select('id,is_taken,scheduled_at')
        .eq('user_id', uid)
        .gte('created_at', bounds.gte)
        .lt('created_at', bounds.lt);
    final medScheduledTask = client
        .from('medication_logs')
        .select('id,is_taken,scheduled_at')
        .eq('user_id', uid)
        .gte('scheduled_at', bounds.gte)
        .lt('scheduled_at', bounds.lt);
    final checksTask = client
        .from('symptom_logs')
        .select()
        .eq('user_id', uid)
        .gte('created_at', week.gte)
        .lt('created_at', week.lt)
        .order('created_at', ascending: false);
    final (fuel, target, supp, medCreated, medScheduled, checks) = await (
      fuelTask,
      targetTask,
      suppTask,
      medCreatedTask,
      medScheduledTask,
      checksTask,
    ).wait;
    final meds = <String, Map<String, dynamic>>{
      for (final row in [...medCreated, ...medScheduled])
        row['id'].toString(): row,
    };
    final intake = [
      ...supp.where(
        (r) =>
            r['supplement_id'] != null &&
            r['supplement_id'].toString().isNotEmpty,
      ),
      ...meds.values,
    ];
    final next =
        intake
            .where((r) => !_taken(r['is_taken']))
            .map(
              (r) => DateTime.tryParse(r['scheduled_at'].toString())?.toLocal(),
            )
            .whereType<DateTime>()
            .where((d) => d.isAfter(now))
            .toList()
          ..sort();
    final dayChecks = checks.where(
      (r) => supabaseLocalYmd(r['created_at']) == supabaseDateOnly(today),
    );
    final pulse = <String, List<num>>{};
    for (final row in checks) {
      final key = supabaseLocalYmd(row['created_at']);
      final value = row['heart_rate'];
      if (key != null && value is num && value.isFinite && value > 0) {
        (pulse[key] ??= []).add(value);
      }
    }
    final trend = localDaysInRange(start, today).map<num?>((day) {
      final values = pulse[supabaseDateOnly(day)];
      if (values == null || values.isEmpty) return null;
      return values.reduce((a, b) => a + b) / values.length;
    }).toList();
    return (
      taken: intake.where((r) => _taken(r['is_taken'])).length,
      total: intake.length,
      calories: fuel.isEmpty ? 0.0 : fuel.last.calories,
      target: target?['calories_target'] is num
          ? target!['calories_target'] as num
          : null,
      checkIn: dayChecks.isEmpty ? null : dayChecks.first,
      pulseTrend: trend,
      nextIntake: next.isEmpty ? null : next.first,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = Localizations.localeOf(context).languageCode == 'bg';
    String tr(String en, String bul) => bg ? bul : en;
    final accent = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: const Text('BIO COMMAND'),
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: tr('Refresh', 'Обнови'),
          ),
        ],
      ),
      body: FutureBuilder<_Summary>(
        future: _summary,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError || !snap.hasData) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr(
                      'Unable to load today’s data.',
                      'Днешните данни не са достъпни.',
                    ),
                  ),
                  TextButton(
                    onPressed: _refresh,
                    child: Text(tr('Retry', 'Опитай отново')),
                  ),
                ],
              ),
            );
          }
          final s = snap.data!;
          final percent = s.total == 0 ? null : s.taken / s.total;
          final check = s.checkIn;
          String measure(String key, String unit) {
            final n = check?[key];
            if (n is! num) return '—';
            return '${n.toStringAsFixed(n == n.roundToDouble() ? 0 : 1)}$unit';
          }

          final mood = check?['mood'];
          final date = DateFormat.yMMMMEEEEd(
            bg ? 'bg' : 'en',
          ).format(DateTime.now());
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                Text(
                  date,
                  style: const TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                CyberPanel(
                  accent: accent,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Daily protocol', 'Дневен протокол'),
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              s.total == 0
                                  ? tr(
                                      'No intake scheduled',
                                      'Няма планиран прием',
                                    )
                                  : tr(
                                      '${s.taken} of ${s.total} completed',
                                      '${s.taken} от ${s.total} изпълнени',
                                    ),
                              style: const TextStyle(color: AppColors.muted),
                            ),
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: widget.onIntake,
                              child: Text(tr('View intake', 'Виж приема')),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      SizedBox(
                        width: 94,
                        height: 94,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox.expand(
                              child: CircularProgressIndicator(
                                value: percent ?? 0,
                                strokeWidth: 7,
                                backgroundColor: AppColors.outline,
                                color: accent,
                              ),
                            ),
                            Text(
                              percent == null
                                  ? '—'
                                  : '${(percent * 100).round()}%',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 25,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: CyberMetric(
                        label: tr('Sleep', 'Сън'),
                        value: measure('sleep_hours', ' h'),
                        icon: Icons.bedtime_outlined,
                        color: AppColors.violet,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CyberMetric(
                        label: tr('Mood', 'Настроение'),
                        value: mood is int && mood >= 1 && mood <= 4
                            ? '$mood / 4'
                            : '—',
                        icon: Icons.sentiment_satisfied_alt,
                        color: AppColors.green,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: CyberMetric(
                        label: tr('Nutrition', 'Хранене'),
                        value: '${s.calories.round()} kcal',
                        detail: s.target == null
                            ? null
                            : tr(
                                'Goal: ${s.target!.round()} kcal',
                                'Цел: ${s.target!.round()} kcal',
                              ),
                        icon: Icons.restaurant_outlined,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CyberMetric(
                        label: tr('Heart rate', 'Пулс'),
                        value: measure('heart_rate', ' bpm'),
                        icon: Icons.favorite_border,
                        color: AppColors.red,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                CyberPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('7-day heart rate', 'Пулс за 7 дни'),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr(
                          'Average of recorded measurements · bpm',
                          'Средно от записаните измервания · bpm',
                        ),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (s.pulseTrend.every((v) => v == null))
                        Text(
                          tr('No measurements yet', 'Все още няма измервания'),
                          style: const TextStyle(color: AppColors.muted),
                        )
                      else
                        _PulseTrend(values: s.pulseTrend),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: widget.onVitals,
                          child: Text(tr('View check-ins', 'Виж записите')),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                CyberPanel(
                  child: Row(
                    children: [
                      Icon(Icons.schedule, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tr('Next planned intake', 'Следващ планиран прием'),
                        ),
                      ),
                      Text(
                        s.nextIntake == null
                            ? '—'
                            : DateFormat.Hm().format(s.nextIntake!),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 19,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (sheet) => SafeArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            leading: const Icon(Icons.restaurant_outlined),
                            title: Text(tr('Food', 'Хранене')),
                            onTap: () {
                              Navigator.pop(sheet);
                              widget.onFuel();
                            },
                          ),
                          ListTile(
                            leading: const Icon(Icons.medication_outlined),
                            title: Text(tr('Intake', 'Прием')),
                            onTap: () {
                              Navigator.pop(sheet);
                              widget.onIntake();
                            },
                          ),
                          ListTile(
                            leading: const Icon(Icons.favorite_border),
                            title: Text(tr('Check-in', 'Здравен запис')),
                            onTap: () {
                              Navigator.pop(sheet);
                              widget.onVitals();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Quick log', 'Бърз запис')),
                ),
                TextButton(
                  onPressed: widget.onReports,
                  child: Text(tr('Open reports', 'Отвори анализите')),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PulseTrend extends StatelessWidget {
  const _PulseTrend({required this.values});
  final List<num?> values;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final max = values.whereType<num>().fold<num>(1, (a, b) => a > b ? a : b);
    final color = Theme.of(context).colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Column(
              children: [
                Text(
                  values[i]?.round().toString() ?? '—',
                  style: const TextStyle(color: AppColors.muted, fontSize: 11),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 64,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: 12,
                      height: values[i] == null ? 0 : 64 * (values[i]! / max),
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${DateTime(now.year, now.month, now.day - (values.length - 1 - i)).day}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 10),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
