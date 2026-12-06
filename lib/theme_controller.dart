import 'package:flutter/material.dart';

class ThemeController {
  static void Function(ThemeMode)? _handler;

  static void register(void Function(ThemeMode) handler) => _handler = handler;
  static void unregister() => _handler = null;
  static void set(ThemeMode mode) => _handler?.call(mode);
}
