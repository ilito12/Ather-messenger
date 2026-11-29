import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/models/admin_models.dart';
import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class AdminPromocodesScreen extends StatefulWidget {
  const AdminPromocodesScreen({super.key});

  @override
  State<AdminPromocodesScreen> createState() => _AdminPromocodesScreenState();
}

class _AdminPromocodesScreenState extends State<AdminPromocodesScreen> {
  final _admin = AdminService();

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _promos = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      // После перезапуска приложения кэш роли может быть пустым — без этого
      // listPromocodes() вернул бы [] вместо данных.
      if (_admin.role == AdminRole.unknown) {
        await _admin.refreshCache();
      }
      final res = await _admin.listPromocodes();
      if (!mounted) return;
      setState(() { _promos = res; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e is AdminException ? e.message : '$e'; _loading = false; });
    }
  }

  Future<void> _openCreateDialog() async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    final codeCtrl = TextEditingController();
    final valueCtrl = TextEditingController(text: '30');
    final maxUsesCtrl = TextEditingController(text: '0');
    String type = 'premium_days';

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: primary.withValues(alpha: 0.3))),
          title: Text('// НОВЫЙ ПРОМОКОД', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 14)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: codeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(color: Colors.white, fontFamily: 'monospace', letterSpacing: 1.5),
                  decoration: _dec(primary, 'КОД', 'ATHERNEW'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: type,
                  dropdownColor: surface,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: _dec(primary, 'ТИП', null),
                  items: const [
                    DropdownMenuItem(value: 'premium_days', child: Text('PREMIUM · дни')),
                    DropdownMenuItem(value: 'discount_percent', child: Text('СКИДКА · %')),
                    DropdownMenuItem(value: 'promo_rub', child: Text('РУБЛИ · ₽')),
                  ],
                  onChanged: (v) => setLocal(() => type = v ?? 'premium_days'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: valueCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: _dec(primary, 'ЗНАЧЕНИЕ', '30'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: maxUsesCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: _dec(primary, 'МАКС. ИСПОЛЬЗОВАНИЙ (0 = ∞)', '0'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Отмена', style: TextStyle(color: primary.withValues(alpha: 0.7)))),
            TextButton(
              onPressed: () {
                if (codeCtrl.text.trim().length < 3) return;
                final v = double.tryParse(valueCtrl.text.trim()) ?? 0;
                if (v <= 0) return;
                Navigator.pop(ctx, true);
              },
              child: Text('СОЗДАТЬ', style: TextStyle(color: primary, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );

    if (result != true) return;

    final cleanCode = codeCtrl.text.trim().toUpperCase();
    final value = double.tryParse(valueCtrl.text.trim()) ?? 0;
    final maxUses = int.tryParse(maxUsesCtrl.text.trim()) ?? 0;

    try {
      await _admin.createPromocode(code: cleanCode, type: type, value: value, maxUses: maxUses > 0 ? maxUses : null);
      _snack('Промокод $cleanCode создан', Colors.green);
      _load();
    } on AdminException catch (e) {
      _snack(e.message, Colors.redAccent);
    } catch (e) {
      _snack('Ошибка: $e', Colors.redAccent);
    }
  }

  InputDecoration _dec(Color primary, String label, String? hint) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: primary.withValues(alpha: 0.7)),
      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.2)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: primary.withValues(alpha: 0.3))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: primary)),
    );
  }

  Future<void> _revoke(Map<String, dynamic> p) async {
    final promoId = p['id']?.toString();
    final code = p['code']?.toString();

    if ((promoId == null || promoId.isEmpty) && (code == null || code.isEmpty)) {
      _snack('Ошибка: Нет ID или кода промокода', Colors.redAccent);
      return;
    }

    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3))),
        title: Text('Отозвать $code?', style: TextStyle(color: theme.primaryColor, fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w700)),
        content: const Text('Промокод больше не будет активироваться.', style: TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Отмена', style: TextStyle(color: theme.primaryColor.withValues(alpha: 0.7)))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ОТОЗВАТЬ', style: TextStyle(color: Color(0xFFFF6B7A), fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;

    try {
      // Передаем ID если есть, иначе code
      await _admin.revokePromocode(promoId ?? code!);
      _snack('Промокод отозван', Colors.orangeAccent);
      _load();
    } on AdminException catch (e) {
      _snack(e.message, Colors.redAccent);
    } catch (e) {
      _snack('Ошибка: $e', Colors.redAccent);
    }
  }

  void _snack(String t, Color c) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t, style: const TextStyle(fontFamily: 'monospace')), backgroundColor: c));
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
        title: Text('// ПРОМОКОДЫ', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1.2, fontSize: 14)),
        actions: [IconButton(icon: Icon(Icons.refresh, color: primary), onPressed: () => _load())],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: surface,
        foregroundColor: primary,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: primary.withValues(alpha: 0.5))),
        onPressed: _openCreateDialog,
        icon: const Icon(Icons.add),
        label: const Text('СОЗДАТЬ', style: TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 11, letterSpacing: 0.8)),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off, color: Colors.redAccent, size: 40),
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12), textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _load,
                      style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.black),
                      child: const Text('ПОВТОРИТЬ'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
        color: primary,
        onRefresh: _load,
        child: _promos.isEmpty
            ? ListView(children: [SizedBox(height: MediaQuery.of(context).size.height * 0.5, child: Center(child: Text('// НЕТ ПРОМОКОДОВ', style: TextStyle(color: primary.withValues(alpha: 0.5), fontFamily: 'monospace', fontSize: 12))))])
            : ListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
          itemCount: _promos.length,
          itemBuilder: (_, i) => _promoTile(_promos[i], primary, surface),
        ),
      ),
    );
  }

  Widget _promoTile(Map<String, dynamic> p, Color primary, Color surface) {
    final code = p['code']?.toString() ?? '';
    final type = p['type']?.toString() ?? '';
    final kind = p['kind']?.toString() ?? '';
    final discount = (p['discount_percent'] as num?)?.toInt() ?? 0;
    final bonus = (p['bonus_days'] as num?)?.toInt() ?? 0;
    final value = (p['value'] as num?)?.toDouble() ?? 0;
    final isActive = p['is_active'] != false;
    final used = (p['used_count'] as num?)?.toInt() ?? 0;
    final maxUses = (p['max_uses'] as num?)?.toInt();

    String valueStr;
    if (kind == 'free_days' || type == 'premium_days') {
      valueStr = '${bonus > 0 ? bonus : value.toInt()} дн.';
    } else if (discount >= 100 || type == 'promo_rub') {
      valueStr = 'бесплатно';
    } else if (discount > 0 || type == 'discount_percent') {
      valueStr = '${discount > 0 ? discount : value.toInt()}%';
    } else if (bonus > 0) {
      valueStr = '+$bonus дн.';
    } else {
      valueStr = 'без скидки';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onLongPress: isActive ? () => _revoke(p) : null,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isActive ? primary.withValues(alpha: 0.3) : Colors.white.withValues(alpha: 0.08)),
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: (isActive ? primary : Colors.grey).withValues(alpha: 0.15),
                    border: Border.all(color: isActive ? primary : Colors.grey, width: 1.4),
                  ),
                  child: Icon(isActive ? Icons.local_offer : Icons.block, color: isActive ? primary : Colors.grey, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(code, style: TextStyle(color: isActive ? primary : Colors.grey, fontSize: 15, fontWeight: FontWeight.w900, fontFamily: 'monospace', letterSpacing: 1.2)),
                      const SizedBox(height: 2),
                      Text('$valueStr  ·  использован $used${maxUses != null ? ' / $maxUses' : ''}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                      if (!isActive) Padding(padding: const EdgeInsets.only(top: 2), child: Text('● ОТОЗВАН', style: TextStyle(color: Colors.grey.withValues(alpha: 0.7), fontSize: 10, fontFamily: 'monospace'))),
                    ],
                  ),
                ),
                if (isActive) IconButton(icon: const Icon(Icons.delete_outline, color: Color(0xFFFF6B7A)), tooltip: 'Отозвать', onPressed: () => _revoke(p)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}