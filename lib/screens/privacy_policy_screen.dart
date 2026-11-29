// lib/screens/privacy_policy_screen.dart
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ather_messenger/theme/app_theme.dart';

class PrivacyPolicyScreen extends StatefulWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  State<PrivacyPolicyScreen> createState() => _PrivacyPolicyScreenState();
}

class _PrivacyPolicyScreenState extends State<PrivacyPolicyScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  final List<Map<String, String?>> _legalSections = [
    {
      'title': '1. Статус информационного посредника (ст. 1253.1 ГК РФ и 149-ФЗ)',
      'content':
      'Сервис выступает исключительно в качестве технического провайдера (информационного посредника). Разработчик и владелец платформы не являются авторами, инициаторами или модераторами передаваемой пользователями информации, не выбирают получателей и не изменяют содержание сообщений.',
      'link': 'https://www.consultant.ru/document/cons_doc_LAW_34683/8d2b07e5e7f13dfc8e03006a8e8055627680005a/',
    },
    {
      'title': '2. Защита персональных данных (ФЗ № 152-ФЗ)',
      'content':
      'В соответствии с ФЗ «О персональных данных» от 27.07.2006 № 152-ФЗ, сервис обрабатывает исключительно минимально необходимый технический идентификатор (UUID) для обеспечения связи.',
      'link': 'http://publication.pravo.gov.ru/Document/View/0001200607290034',
    },
    {
      'title': '3. Тайна переписки и E2EE (Статья 23 Конституции РФ)',
      'content':
      'Каждому гарантируется право на тайну переписки. Передача данных защищена end-to-end шифрованием. Ключи дешифровки генерируются и хранятся исключительно на локальных устройствах пользователей; сервер не имеет технической возможности расшифровать трафик.',
      'link': 'http://publication.pravo.gov.ru/Document/View/0001199312250001',
    },
    {
      'title': '4. Полное ограничение ответственности (AS IS)',
      'content':
      'Приложение предоставляется на условиях «Как есть» (AS IS). Разработчик полностью освобождается от ответственности за любые прямые или косвенные убытки, сбои связи, утерю данных или противоправные действия третьих лиц.',
      'link': null,
    },
    {
      'title': '5. Безотзывная компенсация убытков (Indemnification)',
      'content':
      'Пользователь несет единоличную административную, уголовную и гражданскую ответственность за размещаемый контент и обязуется полностью возместить разработчику любые убытки и штрафы в случае судебных претензий третьих лиц.',
      'link': null,
    },
  ];

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOut,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0.0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    ));

    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _launchUrl(String urlString) async {
    final Uri url = Uri.parse(urlString);
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Не удалось открыть ссылку: $urlString'),
            backgroundColor: AtherColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AtherColors.background,
      appBar: AppBar(
        backgroundColor: AtherColors.surface,
        elevation: 0,
        iconTheme: IconThemeData(color: AtherColors.primary),
        title: Text(
          '// ПРАВОВОЙ ЩИТ И КОМПЛАЕНС',
          style: TextStyle(
            color: AtherColors.primary,
            fontWeight: FontWeight.bold,
            fontSize: 15,
            letterSpacing: 0.8,
          ),
        ),
      ),
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildStatusBanner(),
                const SizedBox(height: 20),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _legalSections.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 14),
                  itemBuilder: (context, index) {
                    final item = _legalSections[index];
                    return _AnimatedLegalCard(
                      index: index,
                      title: item['title']!,
                      content: item['content']!,
                      officialLink: item['link'],
                      onLinkTap: _launchUrl,
                    );
                  },
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBanner() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AtherColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AtherColors.primary.withValues(alpha: 0.5), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AtherColors.primary.withValues(alpha: 0.08),
            blurRadius: 12,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(Icons.verified_user_outlined, color: AtherColors.primary, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'РЕЖИМ ЮРИДИЧЕСКОЙ ЗАЩИТЫ АКТИВЕН',
                  style: TextStyle(
                    color: AtherColors.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Документ устанавливает полное разграничение ответственности и защищает инфраструктуру разработчика согласно законам РФ.',
                  style: TextStyle(color: AtherColors.textSecondary, fontSize: 11, height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedLegalCard extends StatefulWidget {
  final int index;
  final String title;
  final String content;
  final String? officialLink;
  final Function(String) onLinkTap;

  const _AnimatedLegalCard({
    required this.index,
    required this.title,
    required this.content,
    this.officialLink,
    required this.onLinkTap,
  });

  @override
  State<_AnimatedLegalCard> createState() => _AnimatedLegalCardState();
}

class _AnimatedLegalCardState extends State<_AnimatedLegalCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _isHovered
            ? AtherColors.surface.withValues(alpha: 0.9)
            : AtherColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _isHovered
              ? AtherColors.primary
              : AtherColors.primary.withValues(alpha: 0.2),
          width: _isHovered ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              color: AtherColors.primary,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.content,
            style: TextStyle(
              color: AtherColors.textMain,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          if (widget.officialLink != null) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () => widget.onLinkTap(widget.officialLink!),
              onHighlightChanged: (val) => setState(() => _isHovered = val),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.link, size: 14, color: AtherColors.primary),
                  const SizedBox(width: 4),
                  Text(
                    'Официальный источник (pravo.gov.ru)',
                    style: TextStyle(
                      color: AtherColors.primary.withValues(alpha: 0.9),
                      fontSize: 11,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}