# PlistViewer

Lekka, natywna aplikacja macOS (Swift + AppKit `NSOutlineView`) do przeglądania i edycji plików `.plist` (XML oraz Binary) bez zbędnych zależności i reklam.

## Ręczna kompilacja lokalna

```bash
mkdir -p PlistViewer.app/Contents/MacOS
cp Info.plist PlistViewer.app/Contents/Info.plist
swiftc -O -target "$(uname -m)-apple-macosx$(sw_vers -productVersion)" PlistViewer.swift -o PlistViewer.app/Contents/MacOS/PlistViewer
xattr -cr PlistViewer.app && codesign --force --deep --sign - PlistViewer.app
```


## Automatyczny build i Release (GitHub Actions)

Wystarczy wypchnąć tag zaczynający się od `v`, np.:

```bash
git tag v1.0.0
git push origin v1.0.0
```

Workflow `.github/workflows/release.yml` automatycznie skompiluje `PlistViewer.app`, podpisze go lokalnie (`codesign --sign -`), spakuje do archiwum `.zip` wraz z sumą SHA-256 i opublikuje w sekcji **Releases**.
