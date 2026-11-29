import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart'; // TapGestureRecognizer
import 'package:provider/provider.dart';

import 'package:ather_messenger/models/admin_models.dart';
import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'admin_moderation_screen.dart'; // переход в карточку

class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  final _admin = AdminService();
  String _status = 'pending';
  List<Map<String, dynamic>> _reports = [];
  bool _loading = true;
  String? _error;
  String? _actingReportId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_admin.isAdmin) {
      await _admin.refreshCache();
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _admin.listReports(status: _status);
      if (!mounted) return;
      setState(() {
        _reports = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is AdminException ? e.message : '$e';
      });
    }
  }

  Future<void> _resolve(Map<String, dynamic> r, String action) async {
    if (_actingReportId != null) return;
    final id = r['id'].toString();
    final reason = await _askReason(action);
    if (reason == null) return;

    setState(() => _actingReportId = id);
    try {
      await _admin.resolveReport(reportId: id, action: action, reason: reason);
      _snack('Жалоба обработана', Colors.green);
      await _load();
    } on AdminException catch (e) {
      // Точная причина с сервера (error + details/hint).
      _snack(e.message, Colors.redAccent);
    } catch (e) {
      _snack('$e', Colors.redAccent);
    } finally {
      if (mounted) setState(() => _actingReportId = null);
    }
  }

  Future<String?> _askReason(String action) async {
    final ctrl = TextEditingController();
    final label = switch (action) {
      'ban' => 'БАН',
      'warn' => 'Предупреждение',
      _ => 'Отклонить жалобу',
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(label, style: const TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          maxLines: 2,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Опишите причину',
            hintStyle: TextStyle(color: Colors.grey),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    return ctrl.text.trim().isEmpty ? '(без причины)' : ctrl.text.trim();
  }

  void _openUserCard(String userId) {
    if (userId.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserModerationDetailScreen(
          user: {'user_id': userId, 'role': 'user'},
          onRefresh: _load,
        ),
      ),
    );
  }

  void _snack(String t, Color c) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t, style: const TextStyle(fontSize: 12)),
        backgroundColor: c,
        duration: const Duration(seconds: 4),
      ));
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
          '// ЖАЛОБЫ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(icon: Icon(Icons.refresh, color: primary), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: ['pending', 'resolved', 'rejected'].map((s) {
                final selected = _status == s || (s == 'rejected' && _status == 'ignored');
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_label(s)),
                    selected: selected,
                    selectedColor: primary.withValues(alpha: 0.3),
                    onSelected: (_) {
                      setState(() => _status = s);
                      _load();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: primary))
                : _error != null
                    ? _ErrorView(
                        message: _error!,
                        primary: primary,
                        onRetry: _load,
                      )
                    : _reports.isEmpty
                        ? Center(
                            child: Text(
                              '// ПУСТО',
                              style: TextStyle(
                                color: primary.withValues(alpha: 0.5),
                                fontFamily: 'monospace',
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            color: primary,
                            onRefresh: _load,
                            child: ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              itemCount: _reports.length,
                              itemBuilder: (_, i) =>
                                  _tile(_reports[i], primary, surface),
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  String _label(String s) => switch (s) {
        'pending' => 'Ожидают',
        'resolved' => 'Решены',
        _ => 'Отклонены',
      };

  Widget _tile(Map<String, dynamic> r, Color primary, Color surface) {
    final reporter = r['reporter_username'] ?? '—';
    final reported = r['reported_full_name'] ?? r['reported_username'] ?? r['reported_user_id'] ?? '—';
    final reportedUserId = r['reported_user_id']?.toString() ?? '';
    final reason = r['reason'] ?? '';
    final date = r['created_at']?.toString() ?? '';
    final resolution = r['resolution']?.toString();
    final busy = _actingReportId == r['id']?.toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.flag, color: Colors.orangeAccent, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                  children: [
                    TextSpan(text: '@$reporter → '),
                    TextSpan(
                      text: '$reported',
                      style: const TextStyle(
                        decoration: TextDecoration.underline,
                      ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = () => _openUserCard(reportedUserId),
                    ),
                  ],
                ),
              ),
            ),
            if (resolution != null && resolution.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  resolution.toUpperCase(),
                  style: TextStyle(
                    color: primary,
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(_fmt(date), style: const TextStyle(color: Colors.grey, fontSize: 10)),
          ]),
          const SizedBox(height: 4),
          Text(reason, style: const TextStyle(color: Colors.white, fontSize: 12)),
          if (_status == 'pending') ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    icon: const Icon(Icons.block, color: Colors.redAccent, size: 16),
                    label: const Text('BAN', style: TextStyle(color: Colors.redAccent)),
                    onPressed: busy ? null : () => _resolve(r, 'ban'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    icon: const Icon(Icons.warning_amber, color: Colors.orangeAccent, size: 16),
                    label: const Text('WARN', style: TextStyle(color: Colors.orangeAccent)),
                    onPressed: busy ? null : () => _resolve(r, 'warn'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    icon: const Icon(Icons.check, color: Colors.green, size: 16),
                    label: const Text('SKIP', style: TextStyle(color: Colors.green)),
                    onPressed: busy ? null : () => _resolve(r, 'skip'),
                  ),
                ),
              ],
            ),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(),
                ),
              ),
          ],
        ],
      ),
    );
  }

  String _fmt(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.primary, required this.onRetry});

  final String message;
  final Color primary;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, color: primary.withValues(alpha: 0.6), size: 40),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => onRetry(),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.black,
              ),
              child: const Text('ПОВТОРИТЬ'),
            ),
          ],
        ),
      ),
    );
  }
}
