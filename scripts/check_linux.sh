#!/usr/bin/env bash
# Run inside the NoteBW project. Analysis findings are recorded but do not
# prevent tests/build from running; test or build failures stop the script.
set -u

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="$PROJECT_ROOT/reports"
LOG_FILE="$LOG_DIR/check_linux_$(date +%Y%m%d_%H%M%S).log"
mkdir -p "$LOG_DIR"
exec > >(tee -a "$LOG_FILE") 2>&1

cd "$PROJECT_ROOT" || exit 2

echo "========== NoteBW Linux verification =========="
echo "Project: $PROJECT_ROOT"
echo "Log: $LOG_FILE"

if ! command -v flutter >/dev/null 2>&1; then
  echo "[ERROR] Flutter SDK не найден в PATH."
  exit 127
fi

flutter --version || exit $?
echo
echo "[1/4] Resolving dependencies"
flutter pub get || exit $?

echo
echo "[2/4] Static analysis"
ANALYZE_RC=0
flutter analyze || ANALYZE_RC=$?
echo "flutter analyze exit code: $ANALYZE_RC"
echo "Замечания analyzer сохранены в журнале; продолжение проверки." 

echo
echo "[3/4] Tests"
flutter test --no-pub || exit $?

echo
echo "[4/4] Linux release build"
flutter build linux --release --no-pub || exit $?

APP="$PROJECT_ROOT/build/linux/x64/release/bundle/notebw"
if [[ -x "$APP" ]]; then
  echo "[OK] Linux executable: $APP"
else
  echo "[ERROR] Build returned success, but executable not found: $APP"
  exit 3
fi

echo
echo "[DONE] Test and Linux build completed."
echo "Analyzer exit code: $ANALYZE_RC"
echo "Log file: $LOG_FILE"
