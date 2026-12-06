#!/usr/bin/env python3
"""Apply a dark pre-frame background to generated Flutter GTK runners.

Supports current Flutter templates (FlView + first-frame callback) and older
GTK templates. The patch is idempotent and only changes the generated runner.
"""
from __future__ import annotations

from pathlib import Path
import re
import sys

CSS_MARKER = "notebw-window"
CSS_PATCH_TEMPLATE = '''
  // NoteBW: keep the native window dark before Flutter's first frame.
  gtk_widget_set_name(GTK_WIDGET({window}), "notebw-window");
  GtkCssProvider* notebw_css = gtk_css_provider_new();
  gtk_css_provider_load_from_data(
      notebw_css,
      "#notebw-window {{ background-color: #050505; }}",
      -1,
      nullptr);
  gtk_style_context_add_provider(
      gtk_widget_get_style_context(GTK_WIDGET({window})),
      GTK_STYLE_PROVIDER(notebw_css),
      GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  g_object_unref(notebw_css);
'''


def patch_source(source: str) -> tuple[str, bool]:
    """Return patched source and whether any change was made."""
    changed = False

    # Current Flutter templates use FlView's explicit background color.
    # Normalize that color to the same near-black used by the app and splash.
    if "fl_view_set_background_color" in source:
        pattern = re.compile(
            r'(gdk_rgba_parse\s*\(\s*&background_color\s*,\s*)"#[0-9A-Fa-f]{6}"'
        )
        source, count = pattern.subn(r'\1"#050505"', source, count=1)
        changed = changed or count > 0

    # Apply CSS to the GtkWindow after it has been created and sized, but
    # before the first frame callback can show it.
    if CSS_MARKER not in source:
        size_match = re.search(
            r'(?m)^\s*gtk_window_set_default_size\s*\(\s*([^,]+),[^;]*;\s*$',
            source,
        )
        if size_match:
            window_expr = size_match.group(1).strip()
            patch = CSS_PATCH_TEMPLATE.format(window=window_expr)
            insert_at = size_match.end()
            source = source[:insert_at] + patch + source[insert_at:]
            changed = True
        else:
            # Older/custom runners may omit the default-size call. Insert after
            # a recognizable GtkWindow creation statement instead.
            creation = re.search(
                r'(?m)^\s*(?:GtkWindow\s*\*\s*(\w+)\s*=|self->(\w+)\s*=)\s*\n?\s*GTK_WINDOW\s*\(',
                source,
            )
            if creation:
                window_expr = creation.group(1) or f"self->{creation.group(2)}"
                # Avoid trying to inject in the middle of a multi-line
                # assignment; the default-size path is preferred and this
                # fallback is only for compact one-line constructors.
                line_end = source.find(";", creation.end())
                if line_end >= 0:
                    patch = CSS_PATCH_TEMPLATE.format(window=window_expr)
                    source = source[: line_end + 1] + patch + source[line_end + 1 :]
                    changed = True

    # Legacy Flutter runner templates have no explicit FlView background.
    # CSS still covers the native window; the pre-frame splash background is
    # controlled by Flutter's own native splash resources.
    return source, changed


def main() -> int:
    if len(sys.argv) != 2:
        print(
            "usage: configure_linux_window.py linux/runner/my_application.cc",
            file=sys.stderr,
        )
        return 2

    path = Path(sys.argv[1])
    if not path.is_file():
        print(f"Linux runner source not found: {path}", file=sys.stderr)
        return 1

    source = path.read_text(encoding="utf-8")
    if CSS_MARKER in source and (
        "fl_view_set_background_color" not in source
        or '"#050505"' in source
    ):
        print("GTK background already configured for NoteBW.")
        return 0

    patched, changed = patch_source(source)
    if not changed and CSS_MARKER not in patched:
        print(
            "Не удалось определить место GTK-окна в шаблоне Flutter. "
            "Файл не изменён; покажи содержимое linux/runner/my_application.cc.",
            file=sys.stderr,
        )
        return 1

    path.write_text(patched, encoding="utf-8")
    print("GTK-окно настроено: #050505 до первого кадра Flutter.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
