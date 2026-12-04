"""Patches the generated android/ project: permissions, app name, https link queries, minSdk.
Run from the project root after `flutter create --platforms=android`. Safe to run more than once."""
import glob
import os
import re
import sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
mf = os.path.join(root, "android", "app", "src", "main", "AndroidManifest.xml")
if not os.path.exists(mf):
    sys.exit("android/app/src/main/AndroidManifest.xml not found - run `flutter create --platforms=android .` first")

s = open(mf, encoding="utf-8").read()

perms = [
    "android.permission.INTERNET",
    "android.permission.CAMERA",
]
add = ""
for p in perms:
    if p not in s:
        add += f'    <uses-permission android:name="{p}"/>\n'
if add:
    s = s.replace("<application", add + "    <application", 1)

intents = ('        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>\n'
           '        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="http"/></intent>\n')
if 'android:scheme="https"' not in s:
    if "<queries>" in s:                      # Flutter's template already has a <queries> block - add to it
        s = s.replace("<queries>", "<queries>\n" + intents, 1)
    else:
        s = s.replace("</manifest>", "    <queries>\n" + intents + "    </queries>\n</manifest>")

for feat in ("android.hardware.camera", "android.hardware.camera.autofocus"):
    if feat not in s:
        s = s.replace("<application", f'    <uses-feature android:name="{feat}" android:required="false"/>\n    <application', 1)

s = re.sub(r'android:label="[^"]*"', 'android:label="GTS Billing"', s, count=1)
open(mf, "w", encoding="utf-8").write(s)
for need in perms + ['android:scheme="https"']:
    if need not in s:
        sys.exit("PATCH FAILED: " + need + " is missing from AndroidManifest.xml")

# minSdk 23 is needed by the camera scanner; also allow the app to read the loopback sign-in redirect.
for g in glob.glob(os.path.join(root, "android", "app", "build.gradle*")):
    t = open(g, encoding="utf-8").read()
    t2 = re.sub(r"minSdk(Version)?\s*=?\s*(flutter\.minSdkVersion|\d+)", "minSdk = 23", t)
    if t2 != t:
        open(g, "w", encoding="utf-8").write(t2)

# Some plugins (file_picker etc.) are compiled against an older Android API than Flutter's own libraries need.
# Force every plugin module to compile against API 36.
KTS = """
// GTS compileSdk fix
subprojects {
    val bump: (Project) -> Unit = { p ->
        if (p.name != "app") {
            val ext = p.extensions.findByName("android")
            if (ext != null) {
                var done = false
                try { ext.javaClass.getMethod("setCompileSdk", Integer::class.java).invoke(ext, 36); done = true } catch (e: Exception) {}
                if (!done) {
                    try { ext.javaClass.getMethod("setCompileSdkVersion", Int::class.javaPrimitiveType).invoke(ext, 36) } catch (e: Exception) {}
                }
            }
        }
    }
    if (state.executed) bump(this) else afterEvaluate { bump(this) }
}
"""
GROOVY = """
// GTS compileSdk fix
subprojects { sp ->
    def bump = {
        if (sp.name != 'app' && sp.hasProperty('android')) {
            sp.android { compileSdkVersion 36 }
        }
    }
    if (sp.state.executed) { bump() } else { sp.afterEvaluate { bump() } }
}
"""
for name, block in (("build.gradle.kts", KTS), ("build.gradle", GROOVY)):
    g = os.path.join(root, "android", name)
    if os.path.exists(g):
        t = open(g, encoding="utf-8").read()
        if "GTS compileSdk fix" not in t:
            open(g, "w", encoding="utf-8").write(t + "\n" + block)
# Android's lint checker crashes on some plugins with the CI's Java version; it is not needed to build the APK.
LINT_KTS = """
// GTS lint fix
subprojects {
    tasks.configureEach {
        if (name.startsWith("lint")) { enabled = false }
    }
}
"""
LINT_GROOVY = """
// GTS lint fix
subprojects { sp ->
    sp.tasks.configureEach { t -> if (t.name.startsWith('lint')) { t.enabled = false } }
}
"""
for name, block in (("build.gradle.kts", LINT_KTS), ("build.gradle", LINT_GROOVY)):
    g = os.path.join(root, "android", name)
    if os.path.exists(g):
        t = open(g, encoding="utf-8").read()
        if "GTS lint fix" not in t:
            open(g, "w", encoding="utf-8").write(t + "\n" + block)
print("Android project patched.")
