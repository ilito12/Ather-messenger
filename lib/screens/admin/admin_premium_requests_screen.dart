import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminPremiumRequestsScreen extends StatefulWidget {
  const AdminPremiumRequestsScreen({super.key});
  @override
  State<AdminPremiumRequestsScreen> createState() =>
      _AdminPremiumRequestsScreenState();
}

class _AdminPremiumRequestsScreenState
    extends State<AdminPremiumRequestsScreen> {
  final _supabase = Supabase.instance.client;
  final AdminService _admin = AdminService();
  String _status = 'pending';
  List<Map<String, dynamic>> _reqs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await _supabase
          .from('premium_requests')
          .select('*, profiles:user_id(username, full_name)')
          .eq('status', _status)
          .order('created_at', ascending: false)
          .limit(200);
      if (!mounted) return;
      setState(() {
        _reqs = List<Map<String, dynamic>>.from(res);
        _loading = false;
      });
    } catch (e) {
      debugPrint('SYS// PREMREQ: $e');
      if (mounted) setState(() => _loading = false);
    }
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
        title: Text('// PREMIUM ЗАЯВКИ',
            style: TextStyle(
                color: primary, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
        actions: [
          IconButton(icon: Icon(Icons.refresh, color: primary), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: ['pending', 'paid', 'rejected']
                  .map((s) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(_label(s)),
                  selected: _status == s,
                  selectedColor: primary.withValues(alpha: 0.3),
                  onSelected: (_) {
                    setState(() => _status = s);
                    _load();
                  },
                ),
              ))
                  .toList(),
            ),
          ),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: primary))
                : _reqs.isEmpty
                ? Center(
                child: Text('// ПУСТО',
                    style: TextStyle(color: primary.withValues(alpha: 0.5))))
                : ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _reqs.length,
              itemBuilder: (_, i) => _tile(_reqs[i], primary, surface),
            ),
          ),
        ],
      ),
    );
  }

  String _label(String s) {
    switch (s) {
      case 'pending':
        return 'Ожидают';
      case 'paid':
        return 'Оплачены';
      default:
        return 'Отклонены';
    }
  }

  Widget _tile(Map<String, dynamic> r, Color primary, Color surface) {
    final userId = r['user_id'].toString();
    final planId = r['plan_id'].toString();
    final amount = (r['amount_rub'] as num?)?.toDouble() ?? 0;
    final daMsg = r['da_message']?.toString() ?? '';
    final profile = r['profiles'];
    final username = profile is Map ? (profile['username']?.toString() ?? '') : '';
    final id = r['id'].toString();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: primary.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    username.isEmpty ? userId.substring(0, 8) : '@$username',
                    style: TextStyle(
                        color: primary,
                        fontWeight: FontWeight.bold,
                        fontSize: 13),
                  ),
                ),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text('$planId · ${amount.toInt()}₽',
                      style: TextStyle(
                          color: primary,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            if (daMsg.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('DA: $daMsg',
                  style: const TextStyle(color: Colors.grey, fontSize: 10)),
            ],
            if (_status == 'pending') ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      icon: Icon(Icons.check_circle,
                          color: primary, size: 16),
                      label: Text('АКТИВИРОВАТЬ',
                          style: TextStyle(
                              color: primary,
                              fontSize: 11,
                              fontWeight: FontWeight.bold)),
                      onPressed: () => _activate(id, userId, planId),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      icon: const Icon(Icons.cancel,
                          color: Colors.redAccent, size: 16),
                      label: const Text('ОТКЛОНИТЬ',
                          style: TextStyle(
                              color: Colors.redAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.bold)),
                      onPressed: () => _reject(id),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _activate(String reqId, String userId, String planId) async {
    try {
      await _supabase.rpc('activate_premium', params: {
        'p_user_id': userId,
        'p_plan_id': planId,
        'p_payment_method': 'donationalerts_manual',
        'p_payment_ref': reqId,
      });

      await _supabase.from('premium_requests').update({
        'status': 'paid',
        'paid_at': DateTime.now().toIso8601String(),
        'processed_by': _supabase.auth.currentUser?.id,
      }).eq('id', reqId);

      await _admin.logAction('manual_activate_premium',
          targetUser: userId, details: {'plan': planId, 'req': reqId});

      _toast('Premium активирован', Colors.green);
      _load();
    } catch (e) {
      _toast('$e', Colors.redAccent);
    }
  }

  Future<void> _reject(String reqId) async {
    try {
      await _supabase.from('premium_requests').update({
        'status': 'rejected',
        'processed_by': _supabase.auth.currentUser?.id,
      }).eq('id', reqId);
      _toast('Отклонено', Colors.orange);
      _load();
    } catch (e) {
      _toast('$e', Colors.redAccent);
    }
  }

  void _toast(String msg, Color c) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), backgroundColor: c));
  }
}