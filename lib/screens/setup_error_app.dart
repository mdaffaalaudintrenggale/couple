import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../widgets/app_widgets.dart';

/// Layar yang tampil bila Firebase belum dikonfigurasi
/// (`flutterfire configure` belum dijalankan atau gagal).
///
/// Tidak bergantung pada Firebase sehingga tetap bisa dirender.
class SetupErrorApp extends StatelessWidget {
  const SetupErrorApp({super.key, required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Couple Locator',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: _SetupErrorPage(error: error),
    );
  }
}

class _SetupErrorPage extends StatelessWidget {
  const _SetupErrorPage({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
          children: <Widget>[
            Icon(
              Icons.settings_suggest_outlined,
              size: 56,
              color: scheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Konfigurasi Firebase belum lengkap',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Couple Locator membutuhkan proyek Firebase (Authentication + Cloud Firestore). '
              'Jalankan langkah berikut di komputer pengembang:',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            const _Step(
              number: 1,
              text: 'Buat proyek Firebase, lalu aktifkan Authentication > Email/Password dan Cloud Firestore.',
            ),
            const _Step(
              number: 2,
              text: 'Di folder proyek ini, jalankan perintah berikut dan pilih proyek Firebase kamu:',
            ),
            const _CodeBlock('flutterfire configure'),
            const SizedBox(height: 14),
            const _Step(
              number: 3,
              text: 'Deploy aturan keamanan dan indeks Firestore:',
            ),
            const _CodeBlock(
              'firebase deploy --only firestore:rules,firestore:indexes',
            ),
            const SizedBox(height: 14),
            const _Step(number: 4, text: 'Jalankan ulang aplikasi:'),
            const _CodeBlock('flutter run'),
            const SizedBox(height: 18),
            InfoBox(
              icon: Icons.info_outline_rounded,
              text:
                  'Petunjuk lengkap ada di README.md.\n\nDetail teknis: $error',
            ),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          CircleAvatar(
            radius: 12,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Text(
              '$number',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock(this.code);

  final String code;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(left: 34, bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SelectableText(
        code,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
