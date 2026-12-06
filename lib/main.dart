import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';

import 'app_localizations.dart';
import 'home_screen.dart';
import 'locale_controller.dart';
import 'storage.dart';
import 'theme.dart';
import 'theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Do not leave a featureless grey Flutter ErrorWidget on screen in release
  // builds. If a widget still fails to render, show a readable dark diagnostic.
  ErrorWidget.builder = (details) => ColoredBox(
    color: const Color(0xFF0E0F13),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Не удалось отобразить этот экран',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              SelectableText(
                details.exceptionAsString(),
                style: const TextStyle(color: Color(0xFFB9A2FF), fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  // Show the supplied branded dark splash immediately on desktop/mobile while
  // the local database is opened. Android also has a native black launch theme.
  runApp(const _BootSplashApp());
  try {
    await StorageService.init();
    final settings = await StorageService.loadSettings();
    await Future<void>.delayed(const Duration(milliseconds: 320));
    runApp(NoteBWApp(
      initialThemeMode: _themeFromString(settings['theme']),
      initialLanguage: settings['language'] ?? 'ru',
    ));
  } catch (error) {
    runApp(_StartupErrorApp(error: error));
  }
}

ThemeMode _themeFromString(String? value) => switch (value) {
  'light' => ThemeMode.light,
  'system' => ThemeMode.system,
  _ => ThemeMode.dark,
};

class _BootSplashApp extends StatelessWidget {
  const _BootSplashApp();
  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      backgroundColor: Color(0xFF050505),
      body: Center(child: Image(image: AssetImage('assets/icon/notebw_splash.png'), width: 270, height: 270, fit: BoxFit.contain)),
    ),
  );
}

class NoteBWApp extends StatefulWidget {
  final ThemeMode initialThemeMode;
  final String initialLanguage;
  const NoteBWApp({super.key, required this.initialThemeMode, required this.initialLanguage});
  static _NoteBWAppState? _instance;
  static void setTheme(ThemeMode mode) => _instance?._setTheme(mode);
  @override
  State<NoteBWApp> createState() => _NoteBWAppState();
}

class _NoteBWAppState extends State<NoteBWApp> {
  late ThemeMode _themeMode;
  late Locale _locale;
  @override
  void initState() {
    super.initState();
    _themeMode = widget.initialThemeMode;
    _locale = Locale(widget.initialLanguage);
    NoteBWApp._instance = this;
    ThemeController.register(_setTheme);
    LocaleController.register(_setLocale);
  }
  void _setTheme(ThemeMode mode) => setState(() => _themeMode = mode);
  void _setLocale(Locale locale) => setState(() => _locale = locale);
  @override
  void dispose() {
    ThemeController.unregister();
    LocaleController.unregister();
    if (identical(NoteBWApp._instance, this)) NoteBWApp._instance = null;
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'NoteBW',
    debugShowCheckedModeBanner: false,
    locale: _locale,
    themeMode: _themeMode,
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      FlutterQuillLocalizations.delegate,
    ],
    supportedLocales: noteBwSupportedLocales,
    home: const HomeScreen(),
  );
}

class _StartupErrorApp extends StatelessWidget {
  final Object error;
  const _StartupErrorApp({required this.error});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark,
    home: Scaffold(
      backgroundColor: const Color(0xFF0E0F13),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Image.asset('assets/icon/notebw_logo.png', width: 112, height: 112),
            const SizedBox(height: 18),
            const Text('Не удалось открыть хранилище NoteBW', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            SelectableText(error.toString(), textAlign: TextAlign.center),
          ]),
        ),
      ),
    ),
  );
}
