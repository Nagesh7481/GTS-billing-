@echo off
setlocal
echo ============================================================
echo  GTS Billing - Android APK build
echo ============================================================

where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter SDK not found on PATH. Install it from https://docs.flutter.dev/get-started/install/windows
  pause
  exit /b 1
)

if not exist "android" (
  echo Creating the Android project...
  call flutter create --platforms=android --org com.gangutech --project-name gts_billing .
)

where python >nul 2>nul
if errorlevel 1 (
  echo Python not found - needed once to add permissions. Install Python 3 and re-run.
  pause
  exit /b 1
)
python tools\patch_android.py
if errorlevel 1 ( pause & exit /b 1 )

call flutter pub get
if errorlevel 1 ( pause & exit /b 1 )

echo.
echo Checking the code (any "error" lines below need fixing)...
call flutter analyze

call flutter build apk --release
if errorlevel 1 (
  echo.
  echo BUILD FAILED - copy the red messages above and send them to Claude.
  pause
  exit /b 1
)

echo.
echo DONE. Your APK is here:
echo   %cd%\build\app\outputs\flutter-apk\app-release.apk
echo Copy it to the phone (USB, WhatsApp to yourself, or Google Drive) and open it to install.
explorer build\app\outputs\flutter-apk
pause
