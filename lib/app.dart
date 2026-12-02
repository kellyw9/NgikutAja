import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/colors.dart';
import 'core/text.dart';
import 'data/app_state.dart';
import 'features/auth/reset_password_page.dart';
import 'features/service/data_service.dart';
import 'navigation/auth_wrapper.dart';
import 'widgets/connectivity_banner.dart';

class NgikutAjaApp extends StatelessWidget {
  const NgikutAjaApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'NgikutAja',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: syncMessengerKey,
        theme: buildTheme(),
        locale: const Locale('id'),
        supportedLocales: const [Locale('id'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => ConnectivityBanner(child: child ?? const SizedBox.shrink()),
        home: const AuthWrapper(),
        onGenerateRoute: (settings) {
          // Tautan dari email reset password: /reset-password?email=...
          final uri = Uri.parse(settings.name ?? '/');
          if (uri.path == '/reset-password') {
            return MaterialPageRoute(builder: (_) => NewPasswordPage(email: uri.queryParameters['email'] ?? ''));
          }
          return null;
        },
      ),
    );
  }
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.ink,
    primary: AppColors.ink,
    onPrimary: AppColors.white,
    secondary: AppColors.teal,
    surface: AppColors.surface,
    onSurface: AppColors.ink,
    error: AppColors.negative,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.ground,
    fontFamily: AppText.family,
    textTheme: TextTheme(bodyMedium: AppText.body, bodyLarge: AppText.body, titleMedium: AppText.title, labelLarge: AppText.button),
    splashFactory: InkRipple.splashFactory,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: AppColors.ink,
      selectionColor: AppColors.teal.withValues(alpha: .3),
      selectionHandleColor: AppColors.teal,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(4)),
      textStyle: AppText.small.white,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.ink),
  );
}
