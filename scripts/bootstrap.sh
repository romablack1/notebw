#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_MODE="${1:-}"

fail() { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }
[[ -z "$BUILD_MODE" || "$BUILD_MODE" == "--build" ]] || fail 'Использование: ./scripts/bootstrap.sh [--build]'
command -v flutter >/dev/null 2>&1 || fail 'Flutter SDK не найден в PATH. Установи Flutter и открой новый терминал.'
command -v dart >/dev/null 2>&1 || fail 'Dart SDK не найден в PATH. Он обычно устанавливается вместе с Flutter.'
command -v python3 >/dev/null 2>&1 || fail 'Нужен python3 для настройки платформ.'

printf '\n=== NoteBW: проверка исходников ===\n'
[[ -f "$ROOT/pubspec.yaml" ]] || fail "Не найден $ROOT/pubspec.yaml"
[[ -f "$ROOT/lib/main.dart" ]] || fail "Не найден $ROOT/lib/main.dart"
[[ -f "$ROOT/assets/icon/notebw_logo.png" ]] || fail 'Не найден логотип assets/icon/notebw_logo.png'

printf '\n=== NoteBW: генерация платформенных каркасов ===\n'
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
flutter create \
  --project-name notebw \
  --org com.notebw \
  --platforms=android,ios,linux,macos,windows \
  "$TMP/notebw"

# Merge missing generated files into the actual project. Never overwrite
# NoteBW's Dart sources, assets, pubspec, splash resources or prior settings.
for platform in android ios linux macos windows; do
  [[ -d "$TMP/notebw/$platform" ]] || fail "Flutter не создал платформу: $platform"
  mkdir -p "$ROOT/$platform"
  cp -an "$TMP/notebw/$platform/." "$ROOT/$platform/"
done

for root_file in .metadata analysis_options.yaml; do
  if [[ -f "$TMP/notebw/$root_file" && ! -e "$ROOT/$root_file" ]]; then
    cp "$TMP/notebw/$root_file" "$ROOT/$root_file"
  fi
done

# Confirm that Flutter platform files were copied to NoteBW itself, not left
# in the temporary generation directory.
[[ -f "$ROOT/android/app/src/main/AndroidManifest.xml" ]] || fail 'AndroidManifest.xml не попал в проект NoteBW.'
[[ -f "$ROOT/linux/runner/my_application.cc" ]] || fail 'linux/runner/my_application.cc не попал в проект NoteBW.'

printf '\n=== NoteBW: настройка Android и Linux ===\n'
python3 "$ROOT/scripts/configure_android.py" "$ROOT/android/app/src/main/AndroidManifest.xml"
python3 "$ROOT/scripts/configure_linux_window.py" "$ROOT/linux/runner/my_application.cc"

printf '\n=== NoteBW: зависимости ===\n'
cd "$ROOT"
flutter pub get

printf '\n=== NoteBW: иконки и splash ===\n'
dart run flutter_launcher_icons
dart run flutter_native_splash:create

printf '\n=== NoteBW: анализ и тесты ===\n'
ANALYZE_STATUS=0
TEST_STATUS=0
flutter analyze || ANALYZE_STATUS=$?
flutter test || TEST_STATUS=$?
if [[ "$ANALYZE_STATUS" -ne 0 || "$TEST_STATUS" -ne 0 ]]; then
  printf '\nПроверки завершились с ошибками: flutter analyze=%s, flutter test=%s\n' "$ANALYZE_STATUS" "$TEST_STATUS" >&2
  exit 1
fi

if [[ "$BUILD_MODE" == "--build" ]]; then
  printf '\n=== NoteBW: release build Linux ===\n'
  flutter build linux --release
  printf '\n=== NoteBW: release build Android APK ===\n'
  flutter build apk --release
fi

printf '\nГотово. Проект: %s\n' "$ROOT"
printf 'Запуск Linux: cd "%s" && flutter run -d linux\n' "$ROOT"
printf 'Сборка Linux: cd "%s" && flutter build linux --release\n' "$ROOT"
printf 'Сборка Android: cd "%s" && flutter build apk --release\n' "$ROOT"
