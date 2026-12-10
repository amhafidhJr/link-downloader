"""Adds the permissions the app needs to the generated AndroidManifest.xml."""
import pathlib, re

p = pathlib.Path("android/app/src/main/AndroidManifest.xml")
s = p.read_text()
perms = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29"/>
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>
"""
if "android.permission.INTERNET" not in s:
    s = s.replace("<application", perms + "    <application", 1)
if "requestLegacyExternalStorage" not in s:
    s = s.replace("<application", '<application\n        android:requestLegacyExternalStorage="true"', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="Link Downloader"', s, count=1)
p.write_text(s)
print(s)
