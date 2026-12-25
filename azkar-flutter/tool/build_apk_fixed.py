#!/usr/bin/env python3
"""بناء APK يدويًا من غير Gradle، مع دمج موارد مكتبات AndroidX وكلاسات R
والمانيفستات — النسخة الأولى كانت بتاخد classes.jar بس من غير الموارد،
فالتطبيق كان بيقع أول ما يفتح (NoClassDefFoundError لكلاسات R و
ProcessLifecycleOwner)."""
import glob
import os
import re
import shutil
import subprocess
import sys
import zipfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SDK = os.environ.get("ANDROID_HOME", os.path.expanduser("~/workspace/tools/android-sdk"))
JDK = os.environ.get("JAVA_HOME", os.path.expanduser("~/workspace/tools/jdk"))
FLUTTER = os.path.expanduser("~/workspace/tools/flutter/bin/flutter")
BT = os.path.join(SDK, "build-tools/36.0.0")
ANDROID_JAR = os.path.join(SDK, "platforms/android-36/android.jar")
ABI = sys.argv[1] if len(sys.argv) > 1 else "arm64-v8a"
TARGET = {"arm64-v8a": "android-arm64", "x86_64": "android-x64"}[ABI]
WORK = os.path.join(ROOT, f"build/manual-apk-v1-{ABI}")
OLD = os.path.expanduser("~/workspace/dareeba-flutter/build/manual-apk")
PKG = "com.mohamedmagdy.azkar"


def run(cmd, **kw):
    print("+", " ".join(cmd[:6]), "..." if len(cmd) > 6 else "")
    env = dict(os.environ, PATH=os.path.join(JDK, "bin") + ":" + os.environ.get("PATH", ""))
    subprocess.run(cmd, check=True, env=env, **kw)


def main():
    if os.path.isdir(WORK):
        shutil.rmtree(WORK)
    os.makedirs(WORK)

    # 1) مكتبة التطبيق الأصلية + الأصول (arm64)
    run([FLUTTER, "assemble", f"-dTargetPlatform={TARGET}",
         "-dBuildMode=release", "-o", f"build/manual-{ABI}",
         "release_android_application"], cwd=ROOT,
        stdout=subprocess.DEVNULL)
    libapp = os.path.join(ROOT, f"build/manual-{ABI}/app.so")
    libflutter = os.path.expanduser(f"~/workspace/dareeba-flutter/build/manual-libs/{ABI}/libflutter.so")
    flutter_jar = os.path.join(OLD, f"engine-{ABI}/flutter.jar")

    # 2) استخراج موارد كل مكتبات AAR
    res_zips = []
    packages = []
    # موارد التطبيق أولًا (أولوية أعلى)
    app_res_zip = os.path.join(WORK, "res-app.zip")
    run([f"{BT}/aapt2", "compile", "--dir",
         os.path.join(ROOT, "android/app/src/main/res"), "-o", app_res_zip])
    res_zips.append(app_res_zip)

    aars = sorted(glob.glob(os.path.join(OLD, "maven-cache/**/*.aar"),
                             recursive=True))
    for aar in aars:
        z = zipfile.ZipFile(aar)
        names = z.namelist()
        if "AndroidManifest.xml" in names:
            man = z.read("AndroidManifest.xml").decode("utf-8", "ignore")
            m = re.search(r'package="([^"]+)"', man)
            if m and m.group(1) not in packages:
                packages.append(m.group(1))
        res = [n for n in names if n.startswith("res/") and not n.endswith("/")]
        if not res:
            continue
        name = os.path.basename(aar)[:-4]
        dest = os.path.join(WORK, "aar-res", name)
        for n in res:
            out = os.path.join(dest, n[4:])
            os.makedirs(os.path.dirname(out), exist_ok=True)
            open(out, "wb").write(z.read(n))
        zpath = os.path.join(WORK, f"res-{name}.zip")
        run([f"{BT}/aapt2", "compile", "--dir", dest, "-o", zpath])
        res_zips.append(zpath)
    print("library packages:", ":".join(packages))

    # 3) مانيفست مدمج: التطبيق + core + startup/profileinstaller/lifecycle-process
    manifest = f"""<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="{PKG}" android:versionCode="4" android:versionName="1.0.3">
    <uses-sdk android:minSdkVersion="24" android:targetSdkVersion="36"/>
    <permission android:name="{PKG}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"
        android:protectionLevel="signature"/>
    <uses-permission android:name="{PKG}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"/>
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>
    <uses-feature android:name="android.hardware.sensor.compass" android:required="false"/>
    <uses-feature android:name="android.hardware.location.gps" android:required="false"/>
    <queries>
        <intent>
            <action android:name="android.intent.action.PROCESS_TEXT"/>
            <data android:mimeType="text/plain"/>
        </intent>
    </queries>
    <application
        android:label="أذكاري"
        android:name="android.app.Application"
        android:appComponentFactory="androidx.core.app.CoreComponentFactory"
        android:icon="@mipmap/ic_launcher"
        android:extractNativeLibs="true">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTop"
            android:taskAffinity=""
            android:theme="@style/LaunchTheme"
            android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode"
            android:hardwareAccelerated="true"
            android:windowSoftInputMode="adjustResize">
            <meta-data android:name="io.flutter.embedding.android.NormalTheme"
                android:resource="@style/NormalTheme"/>
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
        <provider
            android:name="androidx.startup.InitializationProvider"
            android:authorities="{PKG}.androidx-startup"
            android:exported="false">
            <meta-data android:name="androidx.lifecycle.ProcessLifecycleInitializer"
                android:value="androidx.startup"/>
            <meta-data android:name="androidx.profileinstaller.ProfileInstallerInitializer"
                android:value="androidx.startup"/>
        </provider>
        <receiver
            android:name="androidx.profileinstaller.ProfileInstallReceiver"
            android:directBootAware="false"
            android:enabled="true"
            android:exported="true"
            android:permission="android.permission.DUMP">
            <intent-filter>
                <action android:name="androidx.profileinstaller.action.INSTALL_PROFILE"/>
            </intent-filter>
            <intent-filter>
                <action android:name="androidx.profileinstaller.action.SKIP_FILE"/>
            </intent-filter>
            <intent-filter>
                <action android:name="androidx.profileinstaller.action.SAVE_PROFILE"/>
            </intent-filter>
            <intent-filter>
                <action android:name="androidx.profileinstaller.action.BENCHMARK_OPERATION"/>
            </intent-filter>
        </receiver>
        <receiver
            android:name=".NotifyReceiver"
            android:enabled="true"
            android:exported="false"/>
        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="{PKG}.fileprovider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/file_paths"/>
        </provider>
        <receiver
            android:name=".BootReceiver"
            android:enabled="true"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
                <action android:name="android.intent.action.TIME_SET"/>
                <action android:name="android.intent.action.TIMEZONE_CHANGED"/>
            </intent-filter>
        </receiver>
        <receiver
            android:name=".AzkarWidgetProvider"
            android:exported="true"
            android:label="أذكاري — الصلاة الجاية">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>
                <action android:name="com.mohamedmagdy.azkar.WIDGET_REFRESH"/>
            </intent-filter>
            <meta-data android:name="android.appwidget.provider"
                android:resource="@xml/azkar_widget_info"/>
        </receiver>
        <meta-data android:name="flutterEmbedding" android:value="2"/>
    </application>
</manifest>
"""
    man_path = os.path.join(WORK, "AndroidManifest.xml")
    open(man_path, "w").write(manifest)

    # 4) ربط الموارد وتوليد كلاسات R لكل الحزم
    gen = os.path.join(WORK, "gen")
    os.makedirs(gen)
    base_apk = os.path.join(WORK, "base.apk")
    run([f"{BT}/aapt2", "link", "-o", base_apk, "-I", ANDROID_JAR,
         "--manifest", man_path, "--java", gen,
         "--extra-packages", ":".join(packages),
         "--auto-add-overlay", "--min-sdk-version", "24",
         "--target-sdk-version", "36"] + res_zips)
    r_files = glob.glob(os.path.join(gen, "**/R.java"), recursive=True)
    print("generated R.java:", len(r_files))
    for f in sorted(r_files):
        print("  ", os.path.relpath(f, gen))

    # 5) تجميع الجافا: MainActivity + GeneratedPluginRegistrant + R
    jars = [j for j in sorted(glob.glob(os.path.join(OLD, "androidx/*.jar")))
            if not re.search(r'/(annotation|atomicfu|collection|'
                             r'kotlinx-coroutines-core|lifecycle-common|'
                             r'window-core)-[0-9]|kotlin-stdlib-(jdk7|jdk8|common)',
                             j)]
    classes = os.path.join(WORK, "classes")
    os.makedirs(classes)
    srcs = sorted(glob.glob(os.path.join(
        ROOT, "android/app/src/main/java/com/mohamedmagdy/azkar/*.java"))) + [
        os.path.join(ROOT, "android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java"),
    ] + r_files
    run([f"{JDK}/bin/javac", "-cp",
         ":".join([ANDROID_JAR, flutter_jar] + jars),
         "-d", classes] + srcs)

    # 6) dex
    dex = os.path.join(WORK, "dex")
    os.makedirs(dex)
    class_files = glob.glob(os.path.join(classes, "**/*.class"), recursive=True)
    run([f"{BT}/d8", "--lib", ANDROID_JAR, "--min-api", "24",
         "--output", dex, flutter_jar] + jars + class_files)

    # 7) تجميع APK
    unsigned = os.path.join(WORK, "unsigned.apk")
    shutil.copy(base_apk, unsigned)
    with zipfile.ZipFile(unsigned, "a", zipfile.ZIP_DEFLATED) as z:
        for d in sorted(glob.glob(os.path.join(dex, "classes*.dex"))):
            z.write(d, os.path.basename(d))
        assets = os.path.join(ROOT, f"build/manual-{ABI}/flutter_assets")
        for dirpath, _, files in os.walk(assets):
            for f in files:
                full = os.path.join(dirpath, f)
                arc = "assets/flutter_assets/" + os.path.relpath(full, assets)
                z.write(full, arc)
        # Gradle بيجرّد المكتبات الأصلية؛ libflutter من غير تجريد 147MB
        for src, name in ((libapp, "libapp.so"), (libflutter, "libflutter.so")):
            stripped = os.path.join(WORK, name)
            data = open(src, "rb").read()
            # تجريد صحيح: قص debug/symtab بعد آخر PT_LOAD مع الإبقاء على
            # جدول أقسام صالح للأقسام المحمّلة (اللينكر بيرفض e_shstrndx غلط)
            import struct as _st
            phoff = _st.unpack_from("<Q", data, 32)[0]
            phentsize, phnum = _st.unpack_from("<HH", data, 54)
            shoff = _st.unpack_from("<Q", data, 40)[0]
            shentsize, shnum, shstrndx = _st.unpack_from("<HHH", data, 58)
            end = 0
            for i in range(phnum):
                p_type, _, p_offset, _, _, p_filesz = _st.unpack_from(
                    "<IIQQQQ", data, phoff + i * phentsize)
                if p_type == 1:  # PT_LOAD
                    end = max(end, p_offset + p_filesz)
            if 0 < end < len(data) and shoff:
                secs = []
                for i in range(shnum):
                    secs.append(list(_st.unpack_from(
                        "<IIQQQQIIQQ", data, shoff + i * shentsize)))
                strsec = secs[shstrndx]
                strtab = data[strsec[4]:strsec[4] + strsec[5]]
                def secname(sec):
                    e = strtab.index(b"\x00", sec[0])
                    return strtab[sec[0]:e]
                keep = [secs[0]] + [sec for sec in secs[1:]
                                    if sec[2] & 0x2]  # SHF_ALLOC
                # إعادة ترقيم روابط الأقسام المحفوظة
                old_index = {id(sec): i for i, sec in enumerate(secs)}
                new_index = {old_index[id(sec)]: i
                             for i, sec in enumerate(keep)}
                names = b"\x00"
                for sec in keep[1:]:
                    nm = secname(sec)
                    sec[0] = len(names)
                    names += nm + b"\x00"
                    if sec[6] in new_index:
                        sec[6] = new_index[sec[6]]
                shstr = [len(names), 3, 0, 0, 0, len(names) + 10, 0, 0, 1, 0]
                names += b".shstrtab\x00"
                shstr[5] = len(names)
                keep.append(shstr)
                out = bytearray(data[:end])
                shstr[4] = len(out)
                out += names
                while len(out) % 8:
                    out += b"\x00"
                new_shoff = len(out)
                for sec in keep:
                    out += _st.pack("<IIQQQQIIQQ", *sec)
                _st.pack_into("<Q", out, 40, new_shoff)
                _st.pack_into("<H", out, 60, len(keep))
                _st.pack_into("<H", out, 62, len(keep) - 1)
                data = bytes(out)
            open(stripped, "wb").write(data)
            print(name, "stripped to", len(data) // 1024 // 1024, "MB")
            z.write(stripped, f"lib/{ABI}/{name}")

    aligned = os.path.join(WORK, "aligned.apk")
    run([f"{BT}/zipalign", "-f", "-p", "4", unsigned, aligned])
    out = os.path.join(ROOT, f"build/app/outputs/flutter-apk/azkar-{ABI}-v1.0.3.apk")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    run([f"{BT}/apksigner", "sign", "--ks", os.path.join(OLD, "debug.keystore"),
         "--ks-pass", "pass:android", "--key-pass", "pass:android",
         "--out", out, aligned])
    run([f"{BT}/apksigner", "verify", out])
    print("APK:", out, os.path.getsize(out) // 1024 // 1024, "MB")


if __name__ == "__main__":
    sys.exit(main())
