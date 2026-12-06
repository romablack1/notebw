# NoteBW User Guide

## 1. What NoteBW is for

NoteBW is a local workspace for personal notes and investigation records. It lets you keep regular notes alongside structured records for investigations, evidence/materials, people, assets, and events. Related records can be connected so that information is easier to navigate.

The application is designed for local-first use. Your main records and attachments are stored on your device.

## 2. Working with notes

The home screen displays notes and records as cards. Use search, folders, and labels to find information. You can pin frequently used entries and assign colors to distinguish work areas.

The card menu provides actions such as editing, archiving, and moving an item to the trash. The archive is for records you want to keep but do not need in the active workspace. The trash supports restoring an item; permanent deletion is a separate action.

## 3. Investigations and structured records

Create an investigation workspace, then add related records such as evidence/materials, people, assets, and events. When creating a record from an investigation, select the correct investigation so materials from separate cases do not become mixed.

Built-in templates provide prompts for commonly recorded details. Depending on the record type, these may include a description, source, date and time, file hash, or handling notes. A template is a structured note-taking aid; it does not verify the truth or provenance of the information.

## 4. The editor

The editor supports formatted text, headings, bold, italic, underline, strikethrough, quotes, code, numbered and bulleted lists, and checklists. Undo and redo are available through the editor controls and supported keyboard shortcuts.

Internal links can be written with the `[[Note title]]` syntax. Use links to connect related notes. Backlinks and the knowledge graph help you navigate those relationships.

## 5. The knowledge graph

The graph visualizes links between records. You can create named relationships between two entries and inspect related materials. A relationship is metadata connecting records; it does not change the body of either note.

Review the selected nodes before deleting a relationship. Removing a graph relationship should not be confused with deleting the underlying notes.

## 6. Attachments and Office documents

You can attach images and other files to notes. Text and Markdown files can be opened in the text editor. CSV and TSV files are presented in a table view.

Office documents are kept in their original file formats. The built-in Office viewer is intended for preview and navigation, not full document editing. To edit an original DOCX, XLSX, or PPTX file, open it in LibreOffice or another compatible office application.

## 7. Language and appearance

The interface includes 13 built-in languages:

- Russian
- English
- German
- Spanish
- French
- Italian
- Portuguese
- Polish
- Ukrainian
- Turkish
- Simplified Chinese
- Japanese
- Korean

Choose the interface language in **Settings → Interface language**. Built-in controls, dialogs, and recognized template labels are localized. User-written paragraphs, custom headings, and document contents are not automatically translated.

Light and dark appearance options are also available. Where supported, the app can follow the system theme.

## 8. Backups and exports

Create a full backup before major updates or moving your data to another device. A full backup should include both records and attachments. Store backup archives separately from the active application data directory.

Use JSON export when you need a portable data representation. After creating a backup, verify that the archive can be opened and keep at least one separate copy.

Do not manually delete the NoteBW data directory to troubleshoot the application unless you have already made and checked a backup.

## 9. Local network transfer

The current manual transfer feature is intended for devices on the same trusted local network. It uses HTTP with an access token but does not provide end-to-end encryption. Do not expose its port to the public internet and do not use it over public or untrusted Wi-Fi.

## 10. Privacy and data handling

Everyday use does not require an account or a cloud login. Your notes and files are stored locally by default. Keep your device account protected and maintain separate backups if the material is important.

## 11. Important note about investigation records

A SHA-256 hash can help determine whether a file has changed compared with a previously recorded hash. By itself, it does not prove who acquired the file, when the acquisition happened, or whether a continuous chain of custody was maintained.

NoteBW is not a certified forensic evidence-management system. Follow the evidence handling, retention, and documentation procedures required by your organization or jurisdiction.
