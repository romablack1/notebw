import 'package:flutter/widgets.dart';

class LocaleController {
  static void Function(Locale)? _handler;

  static void register(void Function(Locale) handler) => _handler = handler;
  static void unregister() => _handler = null;
  static void setLanguage(String languageCode) =>
      _handler?.call(Locale(languageCode));
}
