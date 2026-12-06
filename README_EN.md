# NoteBW

**A local workspace for notes and investigation materials.**

NoteBW is a Flutter application for keeping notes, organizing investigation records, attaching files, and linking related materials. Core data is stored locally on the device; everyday use does not require an account, a cloud service, or a paid API.

<img src="docs/images/notebw-logo.webp" alt="NoteBW logo" width="150">

## Features

- Notes, folders, labels, colors, pinned entries, search, archive, and trash with restore.
- Investigation workspaces and structured records for evidence, people, assets, and events.
- Rich-text editor with headings, lists, checklists, quotes, code blocks, undo, and redo.
- Wiki-style links ([[note title]]), backlinks, and a knowledge graph with named relations.
- File attachments, Markdown/text editing, CSV/TSV tables, and Office document preview.
- JSON export and full ZIP backups including attachments.
- Manual device-to-device transfer over a trusted local network.
- Light and dark themes; 13 offline UI languages.

## UI languages

Russian, English, German, Spanish, French, Italian, Portuguese, Polish, Ukrainian, Turkish, Simplified Chinese, Japanese, and Korean.

User-authored note content is not machine-translated when the UI language changes.

## Platforms

The CI pipeline is configured to build Linux x86_64, Windows x86_64, and Android APK packages. macOS and iOS project files are present, but are not part of the current release pipeline.

See the [Russian user guide](docs/USER_GUIDE_RU.md) and [build instructions](docs/BUILD.md).

## Build

Use Flutter 3.50.1:

```bash
flutter pub get
flutter test
flutter build linux --release   # Linux
flutter build apk --release     # Android
```

Build Windows from a Windows host with Visual Studio Build Tools:

```powershell
flutter build windows --release
```

## Data and safety notes

Data is stored locally by default. The current LAN sync implementation uses HTTP with an access token but does not provide end-to-end encryption; do not expose its port to the public internet. The Office viewer is for preview; use an external office suite to edit source documents. NoteBW is not a certified forensic evidence-management system.

## License

No open-source license has been selected yet. Public visibility does not grant reuse or redistribution rights.
