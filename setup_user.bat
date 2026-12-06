
@echo off
setlocal

cd /d "%~dp0"

echo.
echo ==========================================
echo       FIXBACK BATCH 05
echo       HOME PRESENTATION
echo ==========================================

if not exist "mobile\user\pubspec.yaml" (
    echo ERROR: Flutter project not found.
    goto :failed
)

if not exist "design-system\tokens\pubspec.yaml" (
    echo ERROR: Token Core not found.
    goto :failed
)

echo.
echo [1/3] Creating directories...

mkdir "mobile\user\lib\features\home\presentation\screens" 2>nul
mkdir "mobile\user\lib\features\home\presentation\viewmodels" 2>nul
mkdir "mobile\user\lib\features\home\presentation\widgets" 2>nul

echo.
echo [2/3] Creating files...

if not exist "mobile\user\lib\features\home\presentation\screens\home_screen.dart" type nul > "mobile\user\lib\features\home\presentation\screens\home_screen.dart"

if not exist "mobile\user\lib\features\home\presentation\viewmodels\home_viewmodel.dart" type nul > "mobile\user\lib\features\home\presentation\viewmodels\home_viewmodel.dart"

if not exist "mobile\user\lib\features\home\presentation\widgets\home_header.dart" type nul > "mobile\user\lib\features\home\presentation\widgets\home_header.dart"

if not exist "mobile\user\lib\features\home\presentation\widgets\home_location_card.dart" type nul > "mobile\user\lib\features\home\presentation\widgets\home_location_card.dart"

if not exist "mobile\user\lib\features\home\presentation\widgets\ticket_view_selector_sheet.dart" type nul > "mobile\user\lib\features\home\presentation\widgets\ticket_view_selector_sheet.dart"

if not exist "mobile\user\lib\features\home\presentation\widgets\ticket_status_badge.dart" type nul > "mobile\user\lib\features\home\presentation\widgets\ticket_status_badge.dart"

if not exist "mobile\user\lib\features\home\presentation\widgets\ticket_card.dart" type nul > "mobile\user\lib\features\home\presentation\widgets\ticket_card.dart"

if not exist "mobile\user\lib\features\home\presentation\widgets\ticket_feed.dart" type nul > "mobile\user\lib\features\home\presentation\widgets\ticket_feed.dart"

echo.
echo [3/3] Verifying structure...

tree "mobile\user\lib\features\home" /F

echo.
echo BATCH 05 STRUCTURE READY.
pause
exit /b 0

:failed
echo BATCH 05 FAILED.
pause
exit /b 1
