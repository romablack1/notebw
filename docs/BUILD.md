# Сборка NoteBW из исходников

## Требования

- Flutter 3.50.1 (Dart 3.13+ согласно `pubspec.yaml`).
- Git.
- Для Linux: CMake, Ninja, clang, pkg-config и GTK 3 development packages.
- Для Windows: Windows 10/11 и Visual Studio 2022 с workload **Desktop development with C++**.
- Для Android: Android SDK, Android SDK Platform, Build Tools и JDK 17.

## Получение исходников

```bash
git clone https://github.com/romablack1/notebw.git
cd notebw
flutter pub get
flutter test
```

## Linux x86_64

На Ubuntu/Debian runner необходимые пакеты устанавливаются так:

```bash
sudo apt-get update
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev
flutter build linux --release
```

Bundle: `build/linux/x64/release/bundle/`. Запускаемый файл: `build/linux/x64/release/bundle/notebw`.

## Windows x86_64

В терминале PowerShell на Windows с установленным Visual Studio C++ toolchain:

```powershell
flutter build windows --release
```

Bundle: `build/windows/x64/runner/Release/`. Для распространения упакуйте всю папку `Release`, а не только `notebw.exe`.

## Android

```bash
flutter build apk --release
```

APK: `build/app/outputs/flutter-apk/app-release.apk`.

Для публикации в Google Play обычно используют подписанный App Bundle (`flutter build appbundle --release`) с настроенным ключом подписи. Не добавляйте keystore и пароли в Git.

## Тесты и форматирование

```bash
dart format lib test
flutter test
flutter analyze
```

Перед релизом проверьте приложение на реальных устройствах и убедитесь, что резервное копирование/восстановление работает с тестовой базой.

## GitHub Actions

Workflow `.github/workflows/build-release.yml` собирает Linux, Windows и Android при push в `main`, pull request и ручном запуске. Результаты обычных сборок доступны во вкладке **Actions → Artifacts**. При push тега вида `v2.2.19+53` workflow создаёт GitHub Release и прикладывает три пакета.
