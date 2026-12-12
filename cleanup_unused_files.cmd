
@echo off
setlocal EnableExtensions

cd /d "%~dp0" || exit /b 1

echo.
echo ============================================
echo FIXBACK - UNUSED FILE CLEANUP
echo ============================================
echo.

if not exist "go.mod" (
    echo ERROR: Run this script from the FIXBACK repository root.
    exit /b 1
)

git rev-parse --show-toplevel >nul 2>&1
if errorlevel 1 (
    echo ERROR: Git repository was not detected.
    exit /b 1
)

rem Protect local edits to the legacy tests and root ignore file.
set "DIRTY_TARGETS="
for /f "delims=" %%S in ('git status --porcelain -- ".gitignore" "tests/internal" 2^>nul') do (
    set "DIRTY_TARGETS=1"
)

if defined DIRTY_TARGETS (
    echo ERROR: .gitignore or tests/internal has local changes.
    echo Review, commit, or stash those changes before cleanup.
    exit /b 2
)

echo The following will be removed:
echo   - api.exe
echo   - design-system\.dart_tool\
echo   - design-system\build\
echo   - 10 legacy files in tests\internal\
echo.
echo No production source, migration, or Location file is targeted.
echo.

set /p "CONFIRM=Type DELETE to continue: "
if /I not "%CONFIRM%"=="DELETE" (
    echo Cleanup cancelled.
    exit /b 0
)

echo.
echo [1/4] Updating .gitignore...

call :EnsureIgnoreRule "# FIXBACK generated artifacts"
call :EnsureIgnoreRule "/api.exe"
call :EnsureIgnoreRule "/design-system/.dart_tool/"
call :EnsureIgnoreRule "/design-system/build/"

echo [2/4] Removing generated artifacts...

if exist "api.exe" del /f /q "api.exe"
if exist "design-system\.dart_tool" rmdir /s /q "design-system\.dart_tool"
if exist "design-system\build" rmdir /s /q "design-system\build"

echo [3/4] Retiring legacy Go test batches...

del /f /q "tests\internal\README_BATCH_1_TESTING.md" 2>nul
del /f /q "tests\internal\README_BATCH_2_TESTING.md" 2>nul
del /f /q "tests\internal\README_BATCH_4_TESTING.md" 2>nul

del /f /q "tests\internal\batch_1_api.go" 2>nul
del /f /q "tests\internal\batch_1_api_test.go" 2>nul

del /f /q "tests\internal\batch_2_api.go" 2>nul
del /f /q "tests\internal\batch_2_api_test.go" 2>nul

del /f /q "tests\internal\batch_4_rate_limit.go" 2>nul
del /f /q "tests\internal\batch_4_rate_limit_test.go" 2>nul
del /f /q "tests\internal\batch_4_rate_resource_test.go" 2>nul

rem Remove the directory only if it is now empty.
if exist "tests\internal" rmdir "tests\internal" 2>nul

echo [4/4] Verifying cleanup...

if exist "api.exe" goto :CleanupFailed
if exist "design-system\.dart_tool" goto :CleanupFailed
if exist "design-system\build" goto :CleanupFailed

if exist "tests\internal\README_BATCH_1_TESTING.md" goto :CleanupFailed
if exist "tests\internal\README_BATCH_2_TESTING.md" goto :CleanupFailed
if exist "tests\internal\README_BATCH_4_TESTING.md" goto :CleanupFailed

if exist "tests\internal\batch_1_api.go" goto :CleanupFailed
if exist "tests\internal\batch_1_api_test.go" goto :CleanupFailed
if exist "tests\internal\batch_2_api.go" goto :CleanupFailed
if exist "tests\internal\batch_2_api_test.go" goto :CleanupFailed
if exist "tests\internal\batch_4_rate_limit.go" goto :CleanupFailed
if exist "tests\internal\batch_4_rate_limit_test.go" goto :CleanupFailed
if exist "tests\internal\batch_4_rate_resource_test.go" goto :CleanupFailed

findstr /x /c:"/api.exe" ".gitignore" >nul 2>&1
if errorlevel 1 goto :CleanupFailed

findstr /x /c:"/design-system/.dart_tool/" ".gitignore" >nul 2>&1
if errorlevel 1 goto :CleanupFailed

findstr /x /c:"/design-system/build/" ".gitignore" >nul 2>&1
if errorlevel 1 goto :CleanupFailed

echo.
echo ============================================
echo CLEANUP COMPLETED
echo ============================================
echo.
echo No Go or Flutter tests were executed.
echo Review the changes with:
echo   git status --short
echo.
git status --short
exit /b 0

:EnsureIgnoreRule
findstr /x /c:"%~1" ".gitignore" >nul 2>&1
if errorlevel 1 (
    >> ".gitignore" echo %~1
)
exit /b 0

:CleanupFailed
echo.
echo ERROR: Cleanup verification failed.
echo Some files may already have been removed.
echo Review the working tree before retrying.
git status --short
exit /b 5
