#!/usr/bin/env python3
"""Make the generated Android manifest compatible with NoteBW's LAN sync."""
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

ANDROID_NS = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID_NS)
ET.register_namespace("tools", "http://schemas.android.com/tools")


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: configure_android.py path/to/AndroidManifest.xml", file=sys.stderr)
        return 2
    path = Path(sys.argv[1])
    if not path.exists():
        print(f"AndroidManifest.xml not found: {path}", file=sys.stderr)
        return 1
    tree = ET.parse(path)
    root = tree.getroot()
    internet_name = f"{{{ANDROID_NS}}}name"
    cleartext_name = f"{{{ANDROID_NS}}}usesCleartextTraffic"
    label_name = f"{{{ANDROID_NS}}}label"

    if not any(node.tag == "uses-permission" and node.get(internet_name) == "android.permission.INTERNET" for node in root):
        permission = ET.Element("uses-permission", {internet_name: "android.permission.INTERNET"})
        application_index = next((i for i, node in enumerate(list(root)) if node.tag == "application"), len(root))
        root.insert(application_index, permission)

    application = root.find("application")
    if application is None:
        raise SystemExit("AndroidManifest.xml has no <application> element")
    application.set(label_name, "NoteBW")
    # HTTP is limited to the explicit, user-triggered LAN sync feature.
    application.set(cleartext_name, "true")
    tree.write(path, encoding="utf-8", xml_declaration=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
