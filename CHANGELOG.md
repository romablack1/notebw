# Changelog

## 2.2.19+59

- Fixed the rich-text editor inheriting Flutter's red text and yellow double-underline fallback style when Quill default styles were resolved from the State context above the route's Material/Scaffold.
- Resolve Quill defaults from a Builder context beneath a transparent Material ancestor.
- Explicitly set the normal paragraph and placeholder styles to the active theme's readable foreground colors with no decoration. Real user-applied underline formatting remains available in the editor toolbar.
- The fix is in the shared Flutter editor and therefore applies across Android, iOS, Linux, Windows, and macOS rather than being Android-only.
- Added the MIT License and documented five release targets in the README.
- Clarified that investigations have no fixed application-level record-count limit and individual note content has no application-imposed character limit.

## 2.2.19+58

- Removed the invalid root Gradle `afterEvaluate` compileSdk override that failed when Flutter had already evaluated a subproject.
- Pinned `file_picker 10.3.10`. This release sets its Android library compileSdk from `flutter.compileSdkVersion`, while retaining the `FilePickerResult` API used by NoteBW.
- Kept the application compileSdk at Android API 36; the CI installs Android SDK Platform 36.
- Avoided the retracted `file_picker 10.3.11` release and the breaking API changes introduced in file_picker 11/12.

## 2.2.19+57

- Fixed Android plugin module AAR metadata by enforcing compileSdk API 36 across Android subprojects, including the `file_picker` library module. The app already compiled against API 36, but the plugin module had remained on API 34.
- Kept `file_picker 8.3.7` and its existing Dart API to avoid a major-version migration.
- The previous +56 workflow had successful Linux, Windows, macOS, and iOS jobs; Android was the only failed platform. macOS runner queue notices were informational.

## 2.2.19+56

- Removed the code-generation-only `flutter_native_splash` plugin from the app dependency graph. Its generated Android and iOS splash resources are already checked into the repository; excluding the generator avoids its Xcode Swift Package Manager integration during app builds.
- Kept `archive` on 3.x because `excel 4.0.6` depends on `archive ^3.6.1`; existing ZIP import/export and Office generation remain on the supported dependency line.
- Fixed Android release compilation by setting `compileSdk` to API 36, required by the current Android lifecycle plugin.
- Corrected the macOS CI command: `flutter build macos` does not accept the iOS-only `--no-codesign` option.
- Updated GitHub Actions dependencies to Node.js 24-compatible releases and added installation of Android SDK Platform 36.
- Release workflow includes Linux, Windows, Android, macOS, and unsigned iOS build jobs.

## 2.2.19+55

- Added GitHub Actions builds for macOS and iOS using macOS runners.
- macOS artifact is an unsigned app bundle ZIP; Developer ID signing and notarization are not configured.
- iOS artifact is an unsigned Runner.app bundle ZIP, not a ready-to-install IPA. Apple signing and provisioning are required for device installation and distribution.
- Release workflow now waits for Linux, Windows, Android, macOS, and iOS jobs before publishing.

## 2.2.19+54

- Fixed Android 12+ launch theme resources by removing an invalid platform attribute reference. The normal Flutter theme continues to be declared through the activity metadata.
- Switched the public project documentation to English and consolidated the release notes.
- Updated the build workflow to run release packaging on version tags, avoiding duplicate full builds on both the branch push and the tag push.

## 2.2.19+53

- Rewrote the in-app **About** text to describe NoteBW plainly: a local workspace for notes and investigation records.
- Added translations for the About description across all 13 built-in interface languages.
- Added the public project overview, build instructions, user guide, application logo, and an interface screenshot.
- Added GitHub Actions jobs for Linux x86_64, Windows x86_64, and Android APK release builds.

## 2.2.19+52

- Added ten interface languages: Spanish, French, Italian, Portuguese, Polish, Ukrainian, Turkish, Simplified Chinese, Japanese, and Korean.
- Added backward compatibility for the older built-in asset heading “Asset / object”, allowing recognized template labels in existing records to switch language.
- Expanded localization across the editor, file operations, Office viewer, settings, graph, archive, trash, and built-in investigation templates.
- Localized dates and built-in labels in generated Markdown, CSV, and spreadsheet templates.
- User-authored paragraphs and document contents remain unchanged when switching the interface language.

## 2.2.18

- Moved last-edited time and word/character counts into the note editor.
- Improved Markdown rendering in note cards, including headings, emphasis, links, quotes, lists, checklists, tables, and code.
- Added clearer preview truncation and checklist markers.
- Added editor undo/redo controls and keyboard shortcuts.
- Introduced the initial Russian, English, and German interface localization.

## 2.2.0–2.2.16

- Introduced the adaptive card-based home screen, pinned notes, colors, labels, folders, search, archive, and recoverable trash.
- Built the rich-text editor around Flutter Quill, with headings, lists, checklists, formatting controls, and automatic saving.
- Added investigation workspaces, structured evidence/person/asset/event records, internal links, named relationships, backlinks, and the knowledge graph.
- Added Office preview and handoff to external office applications for editing original documents.
- Improved attachment handling and SHA-256 calculation, backup/restore behavior, case selection, duplicate investigation handling, and editor compatibility across Flutter Quill versions.
- Refined the desktop layout and removed redundant controls while preserving note data and attachments.

## Earlier 2.1.x releases

- Improved dependency compatibility and archive import validation.
- Hardened attachment streaming and SHA-256 calculation so large files do not need to be read fully into memory.
