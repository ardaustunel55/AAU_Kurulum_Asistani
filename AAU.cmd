@echo off
setlocal EnableDelayedExpansion
title AAU Kurulum Asistani
chcp 65001 >nul 2>&1

:: Calisma dizinini betigin bulundugu klasore sabitle
cd /d "%~dp0"

:: Parametreleri ayristir (--no-admin: UAC istemeden standart kullanici modunda ac, --conhost: ic bayrak)
set "NO_ADMIN=0"
set "IS_CONHOST=0"
for %%A in (%*) do (
    if /i "%%~A"=="--no-admin" set "NO_ADMIN=1"
    if /i "%%~A"=="--conhost"  set "IS_CONHOST=1"
)

:: Yonetici yetkisi kontrolu (varsayilan olarak tum ozellikler icin UAC istenir; --no-admin ile atlanabilir)
if "%NO_ADMIN%"=="0" (
    net session >nul 2>&1
    if !errorlevel! neq 0 (
        powershell.exe -NoLogo -NoProfile -Command "Start-Process -FilePath 'conhost.exe' -ArgumentList '\"%~f0\" --conhost' -Verb RunAs"
        exit /b !errorlevel!
    )
)

:: Eger conhost ile baslatilmadiysa, tek adimda conhost ile baslat ve bu oturumu sonlandir
if "%IS_CONHOST%"=="0" (
    if "%NO_ADMIN%"=="1" (
        start "" conhost.exe "%~f0" --conhost --no-admin
    ) else (
        start "" conhost.exe "%~f0" --conhost
    )
    exit /b 0
)

:: Konsol boyutunu sabitle (90 kolon x 32 satir)
mode con: cols=90 lines=32 >nul 2>&1

:: Zorunlu dosya ve modul bagimlilik kontrolu
set "MISSING_COUNT=0"
for %%F in (
    "src\main.ps1"
    "data\apps\apps.json"
    "data\profiles\profiles.json"
    "modules\installer\catalog_manager.psm1"
    "modules\installer\winget_installer.psm1"
    "modules\installer\winget_check.psm1"
    "modules\installer\program_manager.psm1"
    "modules\installer\shortcut_manager.psm1"
    "modules\system\hardware_info.psm1"
    "modules\system\system_tools.psm1"
    "modules\system\post_format_tools.psm1"
) do (
    if not exist "%~dp0%%~F" (
        if !MISSING_COUNT! equ 0 (
            color 0C
            echo.
            echo [HATA] Eksik proje dosyalari tespit edildi!
            echo.
        )
        echo   - Eksik: %%~F
        set /a MISSING_COUNT+=1
    )
)

if !MISSING_COUNT! gtr 0 (
    echo.
    echo Toplam !MISSING_COUNT! zorunlu dosya eksik.
    echo Lutfen proje klasor yapisinin eksiksiz oldugundan emin olun veya Start-AAU.ps1 ile guncelleyin.
    echo.
    echo Pencereyi kapatmak icin herhangi bir tusa basin...
    pause >nul
    exit /b 2
)

:: PowerShell 5.1 ile baslat (Standart Kullanici Paneli)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0src\main.ps1"
set "PS_EXIT_CODE=%ERRORLEVEL%"

:: Hata durumunda ekranda kal ve cikis kodunu tutarli sekilde aktar
if !PS_EXIT_CODE! neq 0 (
    echo.
    echo ============================================================================
    echo [UYARI] Program !PS_EXIT_CODE! hata kodu ile sonlandi.
    echo ============================================================================
    echo Ayrintilar icin logs klasorundeki gunluk dosyasini inceleyebilirsiniz.
    echo.
    echo Cikmak icin bir tusa basin...
    pause >nul
)

exit /b !PS_EXIT_CODE!
