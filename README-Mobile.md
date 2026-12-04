# GTS Billing - Android app

Same billing app as the desktop: invoices, quotations, drafts, GST (CGST+SGST or IGST), HSN/SAC search,
barcode scan, purchase bills, documents vault, e-way link. It always uses the store's Google account
(the same Drive folder `GTS`) so bills made on the phone and the PC appear on both.

## One-time setup
1. On the PC, run `make_drive_token.bat` (in the desktop app folder). It signs in once with the store Google
   account and creates `google_token.json`.
2. Copy that file to `assets/google_token.json` here (replace the `{}` placeholder).
   Or, for GitHub builds, paste its contents into a repository secret named `GOOGLE_TOKEN_JSON`.
3. Open the desktop app once as the super user and let it sync - this publishes the staff logins to the phone.

## Google Drive connection
- Best (automatic): add the `GOOGLE_TOKEN_JSON` secret (steps above). The app then connects by itself on first start.
- Without it: open the app, tap **Connect** on the red Drive banner (or Profile / Settings), sign in once with the store account and tap Allow.

## Build the APK
**Option A - GitHub (no installs on your PC)**
1. Create a *private* repository and upload everything in this folder.
2. Add secret `GOOGLE_TOKEN_JSON` (and optionally `GOOGLE_CLIENT_JSON`).
3. Actions tab -> "Build Android APK" -> Run workflow. Download `GTS-Billing-apk` when it finishes.

**Option B - on your PC**
Install Flutter and Android Studio (Android SDK), run `flutter doctor`, then double-click `build.bat`.
The APK is created at `build\app\outputs\flutter-apk\app-release.apk`.

## Install on the phone
1. Copy `app-release.apk` to the phone.
2. Open it; Android asks to allow "Install unknown apps" for the app you opened it from (Files/Chrome) - allow it.
3. Tap Install, then open **GTS Billing** (add it to the home screen from the app drawer if you like).
4. Sign in with the super-user ID/password or a staff login.

Keep the APK and the repository private: they contain the Google sign-in details.
