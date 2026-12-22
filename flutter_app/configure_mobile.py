#!/usr/bin/env python3
"""Apply repeatable mobile pilot settings after flutter create."""
import argparse
from pathlib import Path
import plistlib
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent
NS = "http://schemas.android.com/apk/res/android"
A = "{" + NS + "}"
ET.register_namespace("android", NS)

def android():
    manifest = ROOT / "android/app/src/main/AndroidManifest.xml"
    tree = ET.parse(manifest)
    root = tree.getroot()
    if not any(el.get(A + "name") == "android.permission.INTERNET" for el in root.findall("uses-permission")):
        root.insert(0, ET.Element("uses-permission", {A + "name": "android.permission.INTERNET"}))
    app = root.find("application")
    if app is None:
        raise RuntimeError("Missing Android application")
    app.set(A + "label", "IDE+")
    app.set(A + "usesCleartextTraffic", "false")
    app.set(A + "allowBackup", "false")
    tree.write(manifest, encoding="utf-8", xml_declaration=True)

def ios():
    path = ROOT / "ios/Runner/Info.plist"
    with path.open("rb") as f:
        data = plistlib.load(f)
    data.update({
        "CFBundleDisplayName": "IDE+",
        "CFBundleName": "IDE+",
        "NSCameraUsageDescription": "Fotografar pessoas e usuários com autorização para o cadastro no IDE+.",
        "NSPhotoLibraryUsageDescription": "Selecionar fotografias autorizadas para o cadastro no IDE+."
    })
    with path.open("wb") as f:
        plistlib.dump(data, f, sort_keys=False)

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("platform", choices=["android", "ios"])
    args = parser.parse_args()
    {"android": android, "ios": ios}[args.platform]()
    print("IDE+ mobile configuration applied:", args.platform)
