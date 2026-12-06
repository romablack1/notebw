# Contributing to NoteBW

Thank you for taking an interest in NoteBW. Bug reports, reproducible test cases, documentation improvements, accessibility feedback, translations, and focused pull requests are welcome.

## Before opening an issue

1. Check the existing [issues](https://github.com/romablack1/notebw/issues) to avoid duplicates.
2. Use the **Bug report** form for reproducible defects and **Feature request** for proposed changes.
3. Include the NoteBW version, platform, and Flutter/device details when relevant.
4. Remove personal, confidential, or investigation-related data from logs and attachments before sharing them.

## Development environment

The project uses Flutter **3.50.1**. Use the Flutter SDK's bundled Dart version.

```bash
git clone https://github.com/romablack1/notebw.git
cd notebw
flutter pub get
```

## Local checks

Before submitting a pull request, run:

```bash
dart format lib test
flutter test
flutter analyze
```

If your change affects a particular platform, run its release build where that platform's toolchain is available:

```bash
flutter build linux --release
flutter build apk --release
```

Windows builds require Windows with Visual Studio C++ Build Tools. macOS and iOS builds require macOS and Xcode. The iOS CI artifact is unsigned and is not a ready-to-install IPA.

## Pull request guidelines

- Keep changes focused. Avoid unrelated formatting or broad refactoring in a bug-fix PR.
- Explain the user-visible problem and why the proposed change fixes it.
- Add or update tests when behavior changes.
- Update the README, user guide, build guide, or changelog when the change affects user-facing behavior.
- Include the output of relevant test/build commands in the PR description.
- Do not commit generated build output, local databases, personal notes, credentials, signing keys, or device-specific files.
- Keep `pubspec.lock` in sync when dependency constraints change, and explain dependency changes in the PR.

## Translations

When changing localized strings, update every built-in language consistently. Preserve placeholders such as `{name}`, `{count}`, and other interpolation keys. Do not translate user-authored note content.

## Security and sensitive data

Do not publish real investigation records, evidence, personal information, API tokens, signing material, or private logs in issues or pull requests. Use synthetic examples when reporting a problem.

## Project scope

NoteBW is a local-first notes and investigation workspace. It is not a certified forensic evidence-management system. Please avoid describing it as one in documentation or issue reports.
