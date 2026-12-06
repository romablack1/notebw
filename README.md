<div align="center">
  <img src="docs/images/notebw-logo.webp" alt="NoteBW logo" width="180">
  <h1>NoteBW</h1>
  <p><strong>A local workspace for notes and investigation records.</strong></p>
  <p>Keep notes, files, evidence records, and links between related materials in one desktop and mobile app.</p>
</div>

<p align="center">
  <img alt="Version" src="https://img.shields.io/badge/version-2.2.19%2B59-30343b">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.50.1-02569B?logo=flutter&logoColor=white">
  <img alt="Languages" src="https://img.shields.io/badge/languages-13-5b6b8a">
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-Android%20%7C%20iOS%20%7C%20Linux%20%7C%20macOS%20%7C%20Windows-444444">
</p>

NoteBW is an offline-first note-taking and investigation workspace. Create regular notes and structured investigation records, attach files, organize information, and connect related entries. Your main data stays on your device; everyday use does not require an account, a cloud service, or a paid API.

## Interface preview

<p align="center">
  <img width="1279" height="717" alt="image" src="https://github.com/user-attachments/assets/2f54e677-8a9e-4eb6-b07d-1c453c70922f" />
</p>

## Features

- **Notes and workspaces:** folders, labels, colors, pinned entries, search, archive, and trash with restore. Individual note content has no application-imposed character limit.
- **Investigation records:** structured templates for cases, evidence/materials, people, assets, and events. Each investigation can contain any number of linked records; NoteBW does not impose a fixed per-investigation record-count limit. Practical capacity depends on available device storage and performance.
- **Rich-text editor:** headings, bold/italic/underline/strike, quotes, code, numbered and bulleted lists, checklists, undo, and redo.
- **Linked knowledge:** internal links using `[[note title]]`, backlinks, and a graph of records with named relationships.
- **Attachments and documents:** images and files, Markdown/text editing, CSV/TSV tables, and Office document preview.
- **Backup and export:** JSON export and full ZIP backups that include attachments.
- **Local transfer:** manual transfer between devices on a trusted local network.
- **Personalization:** light and dark themes and 13 built-in interface languages.

## Interface languages

Russian, English, German, Spanish, French, Italian, Portuguese, Polish, Ukrainian, Turkish, Simplified Chinese, Japanese, and Korean.

The interface, built-in templates, editor controls, dialogs, file operations, and settings are localized. User-written paragraphs and document contents are not automatically translated when the UI language changes.

## Supported release targets

| Platform | Package | Build |
|---|---|---|
| Linux x86_64 | TAR.GZ containing the release bundle | GitHub Actions |
| Windows x86_64 | ZIP containing the release bundle | GitHub Actions |
| Android | APK | GitHub Actions |
| macOS | Unsigned `.app` bundle in ZIP | GitHub Actions |
| iOS | Unsigned `Runner.app` bundle in ZIP; requires Apple signing before installation | GitHub Actions |

Open **Releases** to download published packages. CI build artifacts are also available from the Actions workflow runs.

## Build from source

Requirements and detailed commands are in [docs/BUILD.md](docs/BUILD.md). A step-by-step usage guide is available in [docs/USER_GUIDE.md](docs/USER_GUIDE.md).

Quick start with Flutter 3.50.1:

```bash
git clone https://github.com/romablack1/notebw.git
cd notebw
flutter pub get
flutter test
flutter build linux --release
```

For Android:

```bash
flutter build apk --release
```

Build macOS on macOS (the CI artifact is unsigned and not notarized):

```bash
flutter build macos --release
```

Build iOS on macOS (the CI artifact is an unsigned app bundle, not a ready-to-install IPA):

```bash
flutter build ios --release --no-codesign
```

Build Windows on a Windows machine with Visual Studio 2022 and the C++ desktop workload:

```powershell
flutter build windows --release
```

## Data, privacy, and limitations

- NoteBW stores its main notes and attachments locally by default.
- The current local-network transfer uses HTTP with an access token, but it does not provide end-to-end encryption. Do not expose its port to the public internet; use it only on a trusted network.
- The built-in Office viewer is for preview and navigation. Use LibreOffice or another compatible office application to edit original Office files.
- NoteBW is not a certified forensic evidence-management system. A SHA-256 hash can help detect file changes, but does not by itself establish provenance, acquisition time, or chain of custody.

## Contributing and support

Contributions are welcome. Read the [contribution guide](CONTRIBUTING.md) before opening a pull request. Use the [bug report](https://github.com/romablack1/notebw/issues/new?template=bug_report.yml) or [feature request](https://github.com/romablack1/notebw/issues/new?template=feature_request.yml) forms to share feedback.

## License

NoteBW is released under the [MIT License](LICENSE). The license applies to NoteBW's original source code and project files. Third-party dependencies and their bundled components remain subject to their respective licenses.
