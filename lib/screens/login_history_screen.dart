import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/security_service.dart';

class LoginHistoryScreen extends StatefulWidget {
  const LoginHistoryScreen({super.key});

  @override
  State<LoginHistoryScreen> createState() => _LoginHistoryScreenState();
}

class _LoginHistoryScreenState extends State<LoginHistoryScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await SecurityService.listLoginHistory();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Provider.of<ThemeProvider>(context);
    final primary = t.primaryColor;
    final surface = t.surfaceColor;

    return Scaffold(
      backgroundColor: t.backgroundColor,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text('// ИСТОРИЯ ВХОДОВ',
            style: TextStyle(
              color: primary,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
              letterSpacing: 1.2,
            )),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : _items.isEmpty
              ? Center(
                  child: Text('// НЕТ ЗАПИСЕЙ',
                      style: TextStyle(color: primary.withValues(alpha: 0.7))),
                )
              : RefreshIndicator(
                  color: primary,
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _items.length,
                    itemBuilder: (_, i) {
                      final e = _items[i];
                      final dt = e['created_at'] != null
                          ? DateTime.tryParse(e['created_at'].toString())
                              ?.toLocal()
                          : null;
                      final isNew = e['is_new_device'] == true;
                      final isSusp = e['is_suspicious'] == true;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSusp
                                ? Colors.orange.withValues(alpha: 0.6)
                                : primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isSusp ? Icons.warning_amber : Icons.login,
                              color: isSusp ? Colors.orange : primary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    e['device_name']?.toString() ?? 'Unknown',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'IP: ${e['ip_address'] ?? '—'}',
                                    style: const TextStyle(
                                        color: Colors.grey, fontSize: 11),
                                  ),
                                  if (dt != null)
                                    Text(
                                      '${dt.day}.${dt.month}.${dt.year} '
                                      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
                                      style: const TextStyle(
                                          color: Colors.grey, fontSize: 11),
                                    ),
                                ],
                              ),
                            ),
                            if (isNew)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.blueAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text('НОВОЕ',
                                    style: TextStyle(
                                        color: Colors.blueAccent,
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold)),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}