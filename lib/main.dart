import 'package:flutter/material.dart';

import 'core/app_state.dart';
import 'core/store.dart';
import 'screens/login_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.I.init();
  await AppState.I.loadTheme();
  runApp(const GtsBillingApp());
}

class GtsBillingApp extends StatelessWidget {
  const GtsBillingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Color>(
      valueListenable: AppState.I.accent,
      builder: (context, accent, _) => ValueListenableBuilder<bool>(
        valueListenable: AppState.I.dark,
        builder: (context, dark, _) => MaterialApp(
          title: 'GTS Billing',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(accent, dark),
          home: const LoginScreen(),
        ),
      ),
    );
  }
}
