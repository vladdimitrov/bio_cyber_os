import '../../../core/widgets/cyber_ui.dart';
import '../../../core/widgets/cyber_panel.dart';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bio_cyber_os/l10n/app_localizations.dart';

import '../../../core/reports/analytics_models.dart';
import '../../../core/reports/analytics_repository.dart';
import '../../../core/reports/pdf_export_service.dart';
import '../../../core/util/app_day.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key, this.isActive = true});

  final bool isActive;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen>
    with SingleTickerProviderStateMixin {
  late final AnalyticsRepository _repo;
  late final TabController _tabController;

  DateTime _rangeStart = DateTime.now();
  DateTime _rangeEnd = DateTime.now();
  DateTime _dailyExportDate = DateTime.now();

  List<DailyFuelPoint> _fuel = [];
  List<DailyAdherencePoint> _supps = [];
  List<DailyAdherencePoint> _meds = [];
  List<Map<String, dynamic>> _vitals = [];
  bool _vitalsUnavailable = false;

  bool _loading = false;
  int _requestId = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = AnalyticsRepository(Supabase.instance.client);
    _tabController = TabController(length: 4, vsync: this);
    final now = DateTime.now();
    _rangeEnd = DateTime(now.year, now.month, now.day);
    _rangeStart = DateTime(now.year, now.month, now.day - 6);
    _dailyExportDate = _rangeEnd;
    if (widget.isActive) _loadAll();
    AppDay.today.addListener(_onNewDay);
  }

  @override
  void didUpdateWidget(covariant AnalyticsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Entries may have changed on the other screens.
    if (widget.isActive && !oldWidget.isActive) _loadAll();
  }

  /// Moves a range that ended "today" along with the day, keeping its length.
  void _onNewDay() {
    if (!mounted) return;
    final exportDay = AppDay.rollover(_dailyExportDate);
    final end = AppDay.rollover(_rangeEnd);
    if (exportDay != null) setState(() => _dailyExportDate = exportDay);
    if (end == null) return;
    int utcDay(DateTime d) =>
        DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    final days = utcDay(_rangeEnd) - utcDay(_rangeStart);
    setState(() {
      _rangeEnd = end;
      _rangeStart = DateTime(end.year, end.month, end.day - days);
    });
    if (widget.isActive) _loadAll();
  }

  @override
  void dispose() {
    AppDay.today.removeListener(_onNewDay);
    _tabController.dispose();
    super.dispose();
  }

  String _ymd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDateRange: DateTimeRange(start: _rangeStart, end: _rangeEnd),
      helpText: AppLocalizations.of(context)!.selectDateRange,
    );
    if (picked == null) return;
    setState(() {
      _rangeStart = picked.start;
      _rangeEnd = picked.end;
    });
    await _loadAll();
  }

  Future<void> _quickRange(int days) async {
    final now = DateTime.now();
    setState(() {
      _rangeEnd = DateTime(now.year, now.month, now.day);
      _rangeStart = DateTime(now.year, now.month, now.day - days + 1);
    });
    await _loadAll();
  }

  Future<bool> _pickDailyExportDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dailyExportDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return false;
    setState(() => _dailyExportDate = picked);
    return true;
  }

  Future<void> _loadAll() async {
    final request = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fuel = await _repo.fetchFuelSeries(
        rangeStart: _rangeStart,
        rangeEnd: _rangeEnd,
      );
      final sup = await _repo.fetchSupplementAdherence(
        rangeStart: _rangeStart,
        rangeEnd: _rangeEnd,
      );
      final med = await _repo.fetchMedicationAdherence(
        rangeStart: _rangeStart,
        rangeEnd: _rangeEnd,
      );
      List<Map<String, dynamic>> vitals = [];
      bool vitalsUnavailable = false;
      try {
        final uid = _repo.currentUserId;
        if (uid != null) {
          final start = DateTime(
            _rangeStart.year,
            _rangeStart.month,
            _rangeStart.day,
          ).toUtc().toIso8601String();
          final end = DateTime(
            _rangeEnd.year,
            _rangeEnd.month,
            _rangeEnd.day + 1,
          ).toUtc().toIso8601String();
          final client = Supabase.instance.client;
          for (int offset = 0; ; offset += 500) {
            final batch = await client
                .from('symptom_logs')
                .select('created_at,mood,sleep_hours')
                .eq('user_id', uid)
                .gte('created_at', start)
                .lt('created_at', end)
                .order('created_at', ascending: false)
                .range(offset, offset + 499);
            vitals.addAll(batch);
            if (batch.length < 500) break;
          }
        }
      } catch (_) {
        vitalsUnavailable = true;
      }
      if (!mounted || request != _requestId) return;
      setState(() {
        _vitals = vitals;
        _vitalsUnavailable = vitalsUnavailable;
        _fuel = fuel;
        _supps = sup;
        _meds = med;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _printDailyPlan() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await PdfExportService.buildDailyPlanPdfFromSupabase(
        client: Supabase.instance.client,
        date: _dailyExportDate,
      );
      if (!mounted) return;
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name:
            'daily_plan_${_dailyExportDate.year}${_dailyExportDate.month.toString().padLeft(2, '0')}${_dailyExportDate.day.toString().padLeft(2, '0')}.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.pdfError('$e')),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _printWeeklySummary() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await PdfExportService.buildWeeklySummaryPdfFromSupabase(
        client: Supabase.instance.client,
        rangeStart: _rangeStart,
        rangeEnd: _rangeEnd,
      );
      if (!mounted) return;
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'weekly_summary.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.pdfError('$e')),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  void _showExportSheet() {
    final cyan = const Color(0xFF00E5E8);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF070B12),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (ctx) {
        final loc = AppLocalizations.of(ctx)!;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  loc.printExport,
                  style: TextStyle(
                    color: Color(0xFFE6EDF3),

                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: Icon(Icons.today, color: cyan),
                  title: Text(
                    loc.printDailyPlanTitle,
                    style: TextStyle(color: Color(0xFFE6EDF3)),
                  ),
                  subtitle: Text(
                    loc.analyticsDailyPlanSubtitle(_ymd(_dailyExportDate)),
                    style: const TextStyle(
                      color: Color(0xFF757575),
                      fontSize: 11,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickDailyExportDate().then((picked) {
                      if (mounted && picked) _printDailyPlan();
                    });
                  },
                ),
                ListTile(
                  leading: Icon(Icons.table_chart_outlined, color: cyan),
                  title: Text(
                    loc.exportWeeklySummaryTitle,
                    style: TextStyle(color: Color(0xFFE6EDF3)),
                  ),
                  subtitle: Text(
                    loc.analyticsWeeklySubtitle(
                      _ymd(_rangeStart),
                      _ymd(_rangeEnd),
                    ),
                    style: const TextStyle(
                      color: Color(0xFF757575),
                      fontSize: 11,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _printWeeklySummary();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _shortDay(DateTime d) => '${d.month}/${d.day}';

  Widget _fuelTab(AppLocalizations loc) {
    if (_fuel.isEmpty) {
      return Center(
        child: Text(
          loc.analyticsNoDaysInRange,
          style: const TextStyle(
            color: Color(0xFFE6EDF3),
            fontFamily: 'monospace',
          ),
        ),
      );
    }

    final calSpots = <FlSpot>[];
    final glSpots = <FlSpot>[];
    for (var i = 0; i < _fuel.length; i++) {
      calSpots.add(FlSpot(i.toDouble(), _fuel[i].calories));
      glSpots.add(FlSpot(i.toDouble(), _fuel[i].glycemicLoad));
    }

    final maxCal = _fuel.map((e) => e.calories).fold<double>(0, math.max);
    final maxGl = _fuel.map((e) => e.glycemicLoad).fold<double>(0, math.max);
    final maxYCal = maxCal <= 0 ? 1.0 : maxCal * 1.15;
    final maxYGl = maxGl <= 0 ? 1.0 : maxGl * 1.15;

    LineChartData lineData({
      required List<FlSpot> spots,
      required double maxY,
      required Color color,
    }) {
      return LineChartData(
        minX: 0,
        maxX: math.max(0, _fuel.length - 1).toDouble(),
        minY: 0,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: true,
          getDrawingHorizontalLine: (v) =>
              FlLine(color: const Color(0xFF314453), strokeWidth: 1),
          getDrawingVerticalLine: (v) =>
              FlLine(color: const Color(0xFF243340), strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (v, m) => Text(
                v.round().toString(),
                style: const TextStyle(color: Color(0xFF8A9BAD), fontSize: 10),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: math.max(1, (_fuel.length / 6).ceil()).toDouble(),
              getTitlesWidget: (v, m) {
                final i = v.round();
                if (i < 0 || i >= _fuel.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _shortDay(_fuel[i].day),
                    style: const TextStyle(
                      color: Color(0xFF8A9BAD),
                      fontSize: 10,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        borderData: FlBorderData(
          show: true,
          border: const Border(
            bottom: BorderSide(color: Color(0xFF314453)),
            left: BorderSide(color: Color(0xFF314453)),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            color: color,
            barWidth: 3,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(
              show: true,
              color: color.withValues(alpha: 0.12),
            ),
          ),
        ],
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (touched) {
              return touched.map((e) {
                final i = e.x.round();
                if (i < 0 || i >= _fuel.length) return null;
                final d = _fuel[i].day;
                final label =
                    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                return LineTooltipItem(
                  '$label\n${e.y.toStringAsFixed(1)}',
                  const TextStyle(color: Colors.white, fontSize: 12),
                );
              }).toList();
            },
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        CyberMetric(
          label: cyberTr(
            context,
            'Recorded calories in period',
            'Записани калории за периода',
          ),
          value: _fuel
              .fold<double>(0, (sum, p) => sum + p.calories)
              .round()
              .toString(),
          icon: Icons.local_fire_department_outlined,
          color: Theme.of(context).colorScheme.primary,
          detail: 'kcal',
        ),
        const SizedBox(height: 12),

        Text(
          loc.analyticsConsumedCaloriesTitle,
          style: const TextStyle(
            color: Color(0xFFE6EDF3),

            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 8),
        if (maxCal == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              loc.analyticsNoConsumedFood,
              style: const TextStyle(color: Color(0xFF8A9BAD), fontSize: 11),
            ),
          ),
        CyberChart(
          child: SizedBox(
            height: 220,
            child: LineChart(
              lineData(
                spots: calSpots,
                maxY: maxYCal,
                color: const Color(0xFF00E5E8),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          loc.analyticsGlycemicTitle,
          style: const TextStyle(
            color: Color(0xFFE6EDF3),

            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 8),
        if (maxGl == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              loc.analyticsNoGiData,
              style: const TextStyle(color: Color(0xFF8A9BAD), fontSize: 11),
            ),
          ),
        CyberChart(
          child: SizedBox(
            height: 220,
            child: LineChart(
              lineData(
                spots: glSpots,
                maxY: maxYGl,
                color: const Color(0xFF88CCFF),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          loc.analyticsSourceDailyLogs,
          style: TextStyle(
            color: Color(0xFFE6EDF3).withValues(alpha: 0.55),

            fontSize: 10,
          ),
        ),
      ],
    );
  }

  Widget _adherenceTab(
    AppLocalizations loc,
    List<DailyAdherencePoint> data,
    String title, {
    String? sourceLine,
  }) {
    if (data.isEmpty) {
      return Center(
        child: Text(
          loc.analyticsNoDataForRange,
          style: const TextStyle(
            color: Color(0xFFE6EDF3),
            fontFamily: 'monospace',
          ),
        ),
      );
    }

    double maxY = 1;
    for (final d in data) {
      maxY = math.max(maxY, (d.taken + d.missed).toDouble());
    }
    if (maxY <= 0) maxY = 1;
    maxY *= 1.15;

    final groups = <BarChartGroupData>[];
    for (var i = 0; i < data.length; i++) {
      final t = data[i].taken.toDouble();
      final m = data[i].missed.toDouble();
      groups.add(
        BarChartGroupData(
          x: i,
          barsSpace: data.length > 30 ? 1 : 6,
          barRods: [
            BarChartRodData(
              toY: t,
              width: math.min(10, math.max(1, 100 / data.length)),
              color: const Color(0xFF4CAF50),
              borderRadius: BorderRadius.zero,
            ),
            BarChartRodData(
              toY: m,
              width: math.min(10, math.max(1, 100 / data.length)),
              color: const Color(0xFFE53935),
              borderRadius: BorderRadius.zero,
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: CyberMetric(
                label: cyberTr(context, 'Taken', 'Приети'),
                value: data.fold<int>(0, (sum, p) => sum + p.taken).toString(),
                icon: Icons.check_circle_outline,
                color: const Color(0xFF39FF88),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: CyberMetric(
                label: cyberTr(context, 'Missed', 'Пропуснати'),
                value: data.fold<int>(0, (sum, p) => sum + p.missed).toString(),
                icon: Icons.event_busy,
                color: const Color(0xFFFF5277),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        Text(
          title,
          style: const TextStyle(
            color: Color(0xFFE6EDF3),

            fontWeight: FontWeight.w800,
            fontSize: 11,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _LegendDot(
              color: const Color(0xFF4CAF50),
              label: loc.analyticsLegendTaken,
            ),
            const SizedBox(width: 16),
            _LegendDot(
              color: const Color(0xFFE53935),
              label: loc.analyticsLegendMissed,
            ),
          ],
        ),
        const SizedBox(height: 12),
        CyberChart(
          child: SizedBox(
            height: 280,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  getDrawingHorizontalLine: (v) =>
                      FlLine(color: const Color(0xFF314453), strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 36,
                      getTitlesWidget: (v, m) => Text(
                        v.round().toString(),
                        style: const TextStyle(
                          color: Color(0xFF8A9BAD),
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, m) {
                        final i = v.toInt();
                        if (i % math.max(1, (data.length / 6).ceil()) != 0) {
                          return const SizedBox.shrink();
                        }
                        if (i < 0 || i >= data.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _shortDay(data[i].day),
                            style: const TextStyle(
                              color: Color(0xFF8A9BAD),
                              fontSize: 10,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                borderData: FlBorderData(
                  show: true,
                  border: const Border(
                    bottom: BorderSide(color: Color(0xFF314453)),
                    left: BorderSide(color: Color(0xFF314453)),
                  ),
                ),
                barGroups: groups,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          loc.analyticsMissedExplainer,
          style: TextStyle(
            color: Color(0xFFE6EDF3).withValues(alpha: 0.55),

            fontSize: 10,
          ),
        ),
        if (sourceLine != null) ...[
          const SizedBox(height: 10),
          Text(
            sourceLine,
            style: TextStyle(
              color: Color(0xFFE6EDF3).withValues(alpha: 0.55),

              fontSize: 10,
            ),
          ),
        ],
      ],
    );
  }

  Widget _vitalsTab() {
    String t(String en, String bg) => cyberTr(context, en, bg);
    if (_vitalsUnavailable) {
      return Center(
        child: Text(
          t(
            'Structured mood and sleep data unavailable',
            'Структурираните данни за сън и настроение не са достъпни',
          ),
        ),
      );
    }
    double? sleep(Map<String, dynamic> row) {
      final v = double.tryParse(row['sleep_hours'].toString());
      return v != null && v.isFinite && v >= 0 && v <= 24 ? v : null;
    }

    int? mood(Map<String, dynamic> row) {
      final v = int.tryParse(row['mood'].toString());
      return v != null && v >= 0 && v < 4 ? v : null;
    }

    final sleepValues = _vitals.map(sleep).whereType<double>().toList();
    final moodValues = _vitals.map(mood).whereType<int>().toList();
    if (sleepValues.isEmpty && moodValues.isEmpty) {
      return Center(
        child: Text(
          t(
            'No mood or sleep records in this range',
            'Няма записи за сън или настроение в периода',
          ),
        ),
      );
    }
    final rows = _vitals.where((r) => sleep(r) != null || mood(r) != null);
    const emoji = ['😢', '😕', '😊', '🤩'];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        CyberMetric(
          label: t(
            'Average logged sleep',
            'Средна записана продължителност на съня',
          ),
          value: sleepValues.isEmpty
              ? '—'
              : (sleepValues.reduce((a, b) => a + b) / sleepValues.length)
                    .toStringAsFixed(1),
          icon: Icons.bedtime_outlined,
          color: const Color(0xFFB491FF),
          detail: t(
            'Hours · recorded entries only',
            'Часове · само записани стойности',
          ),
        ),
        const SizedBox(height: 10),
        CyberPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t('Mood distribution', 'Разпределение на настроенията'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              for (int i = 0; i < 4; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Text(emoji[i], style: const TextStyle(fontSize: 24)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: LinearProgressIndicator(
                          value: moodValues.isEmpty
                              ? 0
                              : moodValues.where((m) => m == i).length /
                                    moodValues.length,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(moodValues.where((m) => m == i).length.toString()),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          t('Recorded entries', 'Записани стойности'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final row in rows)
          CyberProductCard(
            child: ListTile(
              leading: const Icon(Icons.monitor_heart_outlined),
              title: Text(
                DateTime.tryParse(row['created_at'].toString()) == null
                    ? '—'
                    : _ymd(
                        DateTime.parse(row['created_at'].toString()).toLocal(),
                      ),
              ),
              subtitle: Text(
                [
                  if (sleep(row) != null)
                    '${t('Sleep', 'Сън')}: ${sleep(row)!.toStringAsFixed(1)} h',
                  if (mood(row) != null)
                    '${t('Mood', 'Настроение')}: ${emoji[mood(row)!]}',
                ].join(' · '),
              ),
            ),
          ),
        const SizedBox(height: 80),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF070B12);
    const cyan = Color(0xFF00E5E8);
    final l10n = AppLocalizations.of(context)!;

    final uid = _repo.currentUserId;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: Text(l10n.screenReports),
        actions: [
          IconButton(
            onPressed: _loading || uid == null ? null : _loadAll,
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: cyan,
          unselectedLabelColor: const Color(0xFF8A9BAD),
          indicatorColor: cyan,
          tabs: [
            Tab(text: l10n.navFuel),
            Tab(text: l10n.navSupps),
            Tab(text: l10n.navMeds),
            Tab(text: cyberTr(context, "Vitals", "Витални")),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'analytics_fab',
        onPressed: uid == null ? null : _showExportSheet,
        backgroundColor: bg,
        foregroundColor: cyan,
        icon: const Icon(Icons.print_outlined),
        label: Text(
          l10n.printExport,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
        ),
      ),
      body: uid == null
          ? Center(
              child: Text(
                l10n.msgSignInReports,
                style: const TextStyle(
                  color: Color(0xFFE6EDF3),
                  fontFamily: 'monospace',
                ),
              ),
            )
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  _error!,
                  style: const TextStyle(color: Color(0xFFE6EDF3)),
                ),
              ),
            )
          : Column(
              children: [
                Material(
                  color: bg,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _pickRange,
                          icon: const Icon(Icons.date_range),
                          label: Text(
                            l10n.analyticsRangeButton(
                              _ymd(_rangeStart),
                              _ymd(_rangeEnd),
                            ),
                            style: const TextStyle(fontSize: 12),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: cyan,
                            side: const BorderSide(color: cyan),
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.zero,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final days in [7, 30, 90, 365])
                              ChoiceChip(
                                label: Text(
                                  '$days ${cyberTr(context, 'd', 'д')}',
                                ),
                                selected:
                                    _rangeEnd.difference(_rangeStart).inDays +
                                        1 ==
                                    days,
                                onSelected: (_) => _quickRange(days),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _fuelTab(l10n),
                      _adherenceTab(
                        l10n,
                        _supps,
                        l10n.analyticsSuppAdherenceTitle,
                        sourceLine: l10n.analyticsSourceDailyLogsShort,
                      ),
                      _adherenceTab(
                        l10n,
                        _meds,
                        l10n.analyticsMedAdherenceTitle,
                        sourceLine: l10n.analyticsSourceMedLogs,
                      ),
                      _vitalsTab(),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, color: color),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(color: Color(0xFFE6EDF3), fontSize: 11),
        ),
      ],
    );
  }
}
