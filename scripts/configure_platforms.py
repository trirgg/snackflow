from pathlib import Path
import plistlib
# Idempotently add Android INTERNET permission and app link for Supabase password recovery.
p = Path("android/app/src/main/AndroidManifest.xml")
s = p.read_text()
if "android.permission.INTERNET" not in s:
    idx = s.index(">", s.index("<manifest")) + 1
    s = s[:idx] + '\n    <uses-permission android:name="android.permission.INTERNET" />\n' + s[idx:]
if "io.snackflow.app" not in s:
    idx = s.index("</activity>")
    s = s[:idx] + '''
        <intent-filter>
            <action android:name="android.intent.action.VIEW" />
            <category android:name="android.intent.category.DEFAULT" />
            <category android:name="android.intent.category.BROWSABLE" />
            <data android:scheme="io.snackflow.app" android:host="login-callback" />
        </intent-filter>
        ''' + s[idx:]
p.write_text(s)
p = Path("ios/Runner/Info.plist")
with p.open("rb") as f:
    info = plistlib.load(f)
url_types = info.setdefault("CFBundleURLTypes", [])
if not any("io.snackflow.app" in item.get("CFBundleURLSchemes", []) for item in url_types):
    url_types.append({"CFBundleURLName": "io.snackflow.app", "CFBundleURLSchemes": ["io.snackflow.app"]})
with p.open("wb") as f:
    plistlib.dump(info, f, sort_keys=False)
