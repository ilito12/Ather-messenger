import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

/// Root admin dashboard: live product metrics, 7-day activity chart,
/// home-server heartbeat and one-tap backups executed by the Telegram bot.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final _admin = AdminService();

  bool _loading = true;
  String? _error;
  Map<String, dynamic> _metrics = const {};
  List<Map<String, dynamic>> _activity = const [];
  Map<String, dynamic> _server = const {};
  Map<String, dynamic>? _lastBackup;
  bool _backupBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final results = await Future.wait<Object?>([
      _admin.getMetrics(),
      _admin.getActivity(days: 7),
      _admin.getServerStatus(),
      _admin.getLastBackup(),
    ]);

    if (!mounted) return;

    final metrics = results[0] as Map<String, dynamic>? ?? const {};
    final activity = results[1] as List<Map<String, dynamic>>? ?? const [];
    final server = results[2] as Map<String, dynamic>? ?? const {};
    final lastBackup = results[3] as Map<String, dynamic>?;

    setState(() {
      _metrics = metrics;
      _activity = activity;
      _server = server;
      _lastBackup = lastBackup;
      _loading = false;
      _error = metrics.isEmpty ? 'Не удалось получить метрики администратора' : null;
    });
  }

  Future<void> _runBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);

    try {
      final job = await _admin.requestBackup();
      final jobId = job?['id']?.toString();
      if (jobId == null) {
        throw 'сервер не вернул задание';
      }

      _snack('Бэкап запущен. Бот выполнит его в течение ~15 секунд.',
          Colors.orangeAccent);

      for (var attempt = 0; attempt < 20; attempt++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (!mounted) return;

        final current = await _admin.getJob(jobId);
        if (current == null) continue;

        final status = current['status']?.toString();
        if (status == 'done') {
          final result = current['result'];
          final rows = result is Map ? result['rows'] : null;
          final size = result is Map ? result['size_human'] : null;

          setState(() => _lastBackup = current);
          _snack(
            'Бэкап готов: ${rows ?? '—'} строк · ${size ?? '—'}',
            const Color(0xFF3EE68A),
          );
          return;
        }

        if (status == 'error') {
          setState(() => _lastBackup = current);
          _snack(
            'Бэкап не выполнен: ${current['error'] ?? 'неизвестная ошибка'}',
            Colors.redAccent,
          );
          return;
        }
      }

      _snack('Задание всё ещё выполняется — обновите позже.',
          Colors.orangeAccent);
    } catch (e) {
      _snack('Не удалось запустить бэкап: $e', Colors.redAccent);
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  void _snack(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// ДАШБОРД',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: primary),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : RefreshIndicator(
              color: primary,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
                children: [
                  if (_error != null) _errorBanner(primary, surface),
                  _statusRow(primary, surface),
                  const SizedBox(height: 12),
                  _statsGrid(primary, surface),
                  const SizedBox(height: 18),
                  _activityCard(primary, surface),
                  const SizedBox(height: 18),
                  _serverCard(primary, surface),
                  const SizedBox(height: 18),
                  _backupCard(primary, surface),
                ],
              ),
            ),
    );
  }

  Widget _errorBanner(Color primary, Color surface) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.redAccent, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$_error. Потяните вниз, чтобы повторить.',
              style: const TextStyle(color: Colors.redAccent, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusRow(Color primary, Color surface) {
    final online = _server['online'] == true;
    final heartbeat = _server['heartbeat'];
    final host = heartbeat is Map ? heartbeat['host']?.toString() : null;

    return Row(
      children: [
        Expanded(
          child: _pill(
            icon: online ? Icons.dns : Icons.dns_outlined,
            label: online ? 'СЕРВЕР ОНЛАЙН' : 'СЕРВЕР ОФЛАЙН',
            sub: host == null || host.isEmpty ? 'нет heartbeat' : host,
            color: online ? const Color(0xFF3EE68A) : Colors.redAccent,
            surface: surface,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _pill(
            icon: Icons.monitor_heart_outlined,
            label: 'ОНЛАЙН 10 МИН',
            sub: '${_metrics['sessions_active'] ?? '—'}',
            color: primary,
            surface: surface,
          ),
        ),
      ],
    );
  }

  Widget _pill({
    required IconData icon,
    required String label,
    required String sub,
    required Color color,
    required Color surface,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 9,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statsGrid(Color primary, Color surface) {
    final cards = <Widget>[
      _statCard(
        icon: Icons.people,
        label: 'Всего юзеров',
        value: _metrics['users_total']?.toString() ?? '—',
        color: primary,
        surface: surface,
      ),
      _statCard(
        icon: Icons.person_add,
        label: 'Новых за 24 ч',
        value: _metrics['users_today']?.toString() ?? '—',
        color: primary,
        surface: surface,
      ),
      _statCard(
        icon: Icons.forum,
        label: 'Чатов',
        value: _metrics['chats_total']?.toString() ?? '—',
        color: primary,
        surface: surface,
      ),
      _statCard(
        icon: Icons.message,
        label: 'Сообщений',
        value: _metrics['messages_total']?.toString() ?? '—',
        color: primary,
        surface: surface,
      ),
      _statCard(
        icon: Icons.report_problem,
        label: 'Жалоб в очереди',
        value: _metrics['reports_pending']?.toString() ?? '—',
        color: const Color(0xFFFFBB44),
        surface: surface,
      ),
      _statCard(
        icon: Icons.block,
        label: 'Активных банов',
        value: _metrics['users_banned']?.toString() ?? '—',
        color: const Color(0xFFFF6B7A),
        surface: surface,
      ),
      _statCard(
        icon: Icons.workspace_premium,
        label: 'Premium',
        value: _metrics['premium_total']?.toString() ?? '—',
        color: const Color(0xFFFFC560),
        surface: surface,
      ),
      _statCard(
        icon: Icons.timer_outlined,
        label: 'Сессий активно',
        value: _metrics['sessions_active']?.toString() ?? '—',
        color: const Color(0xFF7FD1FF),
        surface: surface,
      ),
    ];

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.65,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      children: cards,
    );
  }

  Widget _statCard({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
    required Color surface,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              fontFamily: 'monospace',
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.grey, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _activityCard(Color primary, Color surface) {
    final points = _activity;

    var maxMessages = 1;
    for (final point in points) {
      final value = (point['messages'] as num?)?.toInt() ?? 0;
      if (value > maxMessages) maxMessages = value;
    }

    final total = points.fold<int>(
      0,
      (sum, p) => sum + ((p['messages'] as num?)?.toInt() ?? 0),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: primary.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '// АКТИВНОСТЬ · 7 ДНЕЙ',
                style: TextStyle(
                  color: primary.withValues(alpha: 0.85),
                  fontSize: 10,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              Text(
                '$total сообщ.',
                style: const TextStyle(color: Colors.grey, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 190,
            child: points.isEmpty
                ? const Center(
                    child: Text(
                      'Нет данных за период',
                      style: TextStyle(color: Colors.grey, fontSize: 11),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minY: 0,
                      maxY: (maxMessages * 1.35).ceilToDouble(),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: (maxMessages / 4).ceilToDouble(),
                        getDrawingHorizontalLine: (value) => FlLine(
                          color: Colors.white.withValues(alpha: 0.06),
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 30,
                            interval: (maxMessages / 4).ceilToDouble(),
                            getTitlesWidget: (value, meta) => Text(
                              value.toInt().toString(),
                              style: const TextStyle(
                                color: Colors.grey,
                                fontSize: 9,
                              ),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 22,
                            interval: 1,
                            getTitlesWidget: (value, meta) {
                              final index = value.round();
                              if (index < 0 || index >= points.length) {
                                return const SizedBox.shrink();
                              }
                              final day = DateTime.tryParse(
                                points[index]['day']?.toString() ?? '',
                              );
                              if (day == null) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${day.day}',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 9,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      lineTouchData: LineTouchData(
                        enabled: true,
                        touchTooltipData: LineTouchTooltipData(
                          tooltipBorderRadius: BorderRadius.circular(8),
                          getTooltipColor: (_) => Colors.black87,
                          getTooltipItems: (spots) => spots.map((spot) {
                            final index = spot.x.round();
                            final day = index >= 0 && index < points.length
                                ? points[index]['day']?.toString() ?? ''
                                : '';
                            return LineTooltipItem(
                              '${spot.y.toInt()} сообщ.\n$day',
                              TextStyle(
                                color: primary,
                                fontSize: 10,
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.bold,
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: [
                            for (var i = 0; i < points.length; i++)
                              FlSpot(
                                i.toDouble(),
                                ((points[i]['messages'] as num?)?.toInt() ?? 0)
                                    .toDouble(),
                              ),
                          ],
                          isCurved: true,
                          curveSmoothness: 0.25,
                          barWidth: 2.4,
                          color: primary,
                          dotData: const FlDotData(show: false),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                primary.withValues(alpha: 0.28),
                                primary.withValues(alpha: 0.01),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _serverCard(Color primary, Color surface) {
    final online = _server['online'] == true;
    final heartbeat =
        _server['heartbeat'] is Map ? _server['heartbeat'] as Map : const {};
    final lastSeenRaw = heartbeat['last_seen']?.toString();
    final lastSeen = lastSeenRaw == null ? null : DateTime.tryParse(lastSeenRaw);

    final cpu = heartbeat['cpu_percent'];
    final ram = heartbeat['ram_percent'];
    final disk = heartbeat['disk_percent'];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (online ? const Color(0xFF3EE68A) : Colors.redAccent)
              .withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                online ? Icons.dns : Icons.dns_outlined,
                color: online ? const Color(0xFF3EE68A) : Colors.redAccent,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                online ? 'ДОМАШНИЙ СЕРВЕР ОНЛАЙН' : 'ДОМАШНИЙ СЕРВЕР ОФЛАЙН',
                style: TextStyle(
                  color: online ? const Color(0xFF3EE68A) : Colors.redAccent,
                  fontSize: 10,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.6,
                ),
              ),
              const Spacer(),
              Text(
                _formatLastSeen(lastSeen),
                style: const TextStyle(color: Colors.grey, fontSize: 9),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _metricBar(
                  label: 'CPU',
                  value: (cpu as num?)?.toDouble(),
                  color: primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _metricBar(
                  label: 'RAM',
                  value: (ram as num?)?.toDouble(),
                  color: const Color(0xFF7FD1FF),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _metricBar(
                  label: 'DISK',
                  value: (disk as num?)?.toDouble(),
                  color: const Color(0xFFFFC560),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${heartbeat['host'] ?? '—'} · Ather bot ${heartbeat['version'] ?? '—'} · '
            'uptime ${_formatUptime((heartbeat['uptime_seconds'] as num?)?.toInt())}',
            style: const TextStyle(color: Colors.grey, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _metricBar({
    required String label,
    required double? value,
    required Color color,
  }) {
    final percent = (value ?? 0).clamp(0, 100);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Colors.grey,
                fontSize: 9,
                fontFamily: 'monospace',
              ),
            ),
            const Spacer(),
            Text(
              value == null ? '—' : '${percent.toStringAsFixed(0)}%',
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: percent / 100,
            minHeight: 5,
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _backupCard(Color primary, Color surface) {
    final job = _lastBackup;
    final status = job?['status']?.toString();
    final result = job?['result'];
    final rows = result is Map ? result['rows'] : null;
    final size = result is Map ? result['size_human'] : null;
    final finishedAtRaw = job?['finished_at']?.toString();
    final finishedAt =
        finishedAtRaw == null ? null : DateTime.tryParse(finishedAtRaw);

    String summary;
    if (status == 'done') {
      summary = 'Последний бэкап: ${rows ?? '—'} строк · ${size ?? '—'}';
    } else if (status == 'error') {
      summary = 'Последний бэкап не удался: ${job?['error'] ?? '—'}';
    } else if (status == 'pending' || status == 'running') {
      summary = 'Бэкап выполняется…';
    } else {
      summary = 'Бэкапов ещё не было';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: primary.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '// ОБСЛУЖИВАНИЕ',
            style: TextStyle(
              color: primary.withValues(alpha: 0.85),
              fontSize: 10,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            summary,
            style: TextStyle(
              color: status == 'error' ? Colors.redAccent : Colors.grey,
              fontSize: 11,
            ),
          ),
          if (finishedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Завершён: ${_formatDateTime(finishedAt)}',
              style: const TextStyle(color: Colors.grey, fontSize: 10),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _backupBusy ? null : _runBackup,
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.black,
                disabledBackgroundColor: primary.withValues(alpha: 0.2),
                disabledForegroundColor: Colors.grey,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _backupBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.black,
                      ),
                    )
                  : const Icon(Icons.backup_outlined, size: 18),
              label: Text(
                _backupBusy ? 'БЭКАП ВЫПОЛНЯЕТСЯ…' : 'БЭКАП',
                style: const TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Кнопка создаёт задание в очереди. Бот на домашнем сервере '
            'забирает его в течение 15 секунд и присылает отчёт в Telegram.',
            style: TextStyle(color: Colors.grey, fontSize: 9, height: 1.4),
          ),
        ],
      ),
    );
  }

  static String _formatLastSeen(DateTime? value) {
    if (value == null) return 'нет данных';
    final diff = DateTime.now().toUtc().difference(value.toUtc());
    if (diff.inSeconds < 60) return '${diff.inSeconds} с назад';
    if (diff.inMinutes < 60) return '${diff.inMinutes} мин назад';
    if (diff.inHours < 24) return '${diff.inHours} ч назад';
    return '${diff.inDays} д назад';
  }

  static String _formatDateTime(DateTime value) {
    final local = value.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day.$month.${local.year} $hour:$minute';
  }

  static String _formatUptime(int? seconds) {
    if (seconds == null || seconds <= 0) return '—';
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    if (days > 0) return '$days д $hours ч';
    final minutes = (seconds % 3600) ~/ 60;
    return '$hours ч $minutes мин';
  }
}
