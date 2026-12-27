import 'package:material_ui/material_ui.dart';

import 'core/theme.dart';
import 'screens/auth_gate.dart';

/// Akar aplikasi Couple Locator.
class CoupleLocatorApp extends StatelessWidget {
  const CoupleLocatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Couple Locator',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      locale: const Locale('id', 'ID'),
      supportedLocales: const <Locale>[Locale('id', 'ID')],
      // GlobalMaterialLocalizations (termasuk delegate widget & cupertino)
      // diekspor oleh material_ui; string bawaan Material jadi berbahasa Indonesia.
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const AuthGate(),
    );
  }
}
