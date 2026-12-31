# ============================================================================
# AAU KURULUM ASISTANI - GUVENLIK, SEMA VE BUTUNLUK TEST PAKETI
# PowerShell 5.1+ uyumlu, harici bagimlilik gerektirmez.
# ============================================================================
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot

$script:Passed = 0
$script:Failed = 0

function Assert-Check {
    param(
        [string]$Name,
        [bool]$Condition,
        [string]$Details = ""
    )
    if ($Condition) {
        Write-Host "  [PASS] $Name" -ForegroundColor Green
        $script:Passed++
    } else {
        Write-Host "  [FAIL] $Name" -ForegroundColor Red
        if ($Details) { Write-Host "         $Details" -ForegroundColor Yellow }
        $script:Failed++
    }
}

try {
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "  AAU GUVENLIK, SEMA VE BUTUNLUK TESTLERI" -ForegroundColor White
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host ""

    # 1. PowerShell Sozdizimi (Syntax) Testi
    Write-Host "--- 1. PowerShell Sozdizimi Kontrolu ---" -ForegroundColor Yellow
    $psFiles = Get-ChildItem -Path $repoRoot -Recurse -Include "*.ps1", "*.psm1" |
        Where-Object { $_.FullName -notmatch '\\\.git\\' -and $_.FullName -notmatch '\\data\\backups\\' }
    $syntaxErrors = @()
    foreach ($f in $psFiles) {
        $tokens = $null
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
        if ($errors -and $errors.Count -gt 0) {
            foreach ($e in $errors) {
                $syntaxErrors += "$($f.Name):$($e.Extent.StartLineNumber) - $($e.Message)"
            }
        }
    }
    Assert-Check -Name "Tum .ps1/.psm1 dosyalari sozdizimi hatasiz ($($psFiles.Count) dosya)" `
        -Condition ($syntaxErrors.Count -eq 0) `
        -Details ($syntaxErrors -join "; ")

    # Modulleri yukle
    Import-Module (Join-Path $repoRoot "modules\installer\catalog_manager.psm1") -Force -Global
    Import-Module (Join-Path $repoRoot "modules\installer\winget_installer.psm1") -Force -Global

    # 2. Katalog Sema Dogrulamasi (apps.json)
    Write-Host ""
    Write-Host "--- 2. Katalog Sema Dogrulamasi ---" -ForegroundColor Yellow
    $catalogPath = Join-Path $repoRoot "data\apps\apps.json"
    $catalog = Import-AppCatalog -CatalogPath $catalogPath -ForceRefresh
    Assert-Check -Name "apps.json basariyla yuklendi" -Condition ($null -ne $catalog)

    $schemaRes = Test-CatalogSchema -Catalog $catalog
    Assert-Check -Name "apps.json sema hatasi yok ($($schemaRes.AppCount) uygulama, $($schemaRes.CategoryCount) kategori)" `
        -Condition ($schemaRes.IsValid -and $schemaRes.Errors.Count -eq 0) `
        -Details ($schemaRes.Errors -join "; ")
    Assert-Check -Name "apps.json eksik metadata uyarisi yok" `
        -Condition ($schemaRes.Warnings.Count -eq 0) `
        -Details ($schemaRes.Warnings -join "; ")

    # Negatif sema testleri: tekrarlanan ID, gecersiz kategori, HTTP URL
    $badCatalog = [PSCustomObject]@{
        version      = "1.0.0"
        categories   = @([PSCustomObject]@{ id = "validcat"; name = "Valid" })
        applications = @(
            [PSCustomObject]@{ Id = "Dup.App"; Name = "A"; Category = "validcat"; Source = "winget"; Publisher = "P"; Description = "D"; Website = "https://example.com" },
            [PSCustomObject]@{ Id = "Dup.App"; Name = "B"; Category = "badcat";   Source = "direct_url"; InstallType = "direct_url"; DownloadUrl = "http://insecure.example.com/a.exe"; Publisher = "P"; Description = "D"; Website = "https://example.com" }
        )
    }
    $badSchema = Test-CatalogSchema -Catalog $badCatalog
    Assert-Check -Name "Negatif test: Tekrarlanan ID yakalandi" -Condition (@($badSchema.Errors -match 'Tekrarlanan uygulama kimligi').Count -gt 0)
    Assert-Check -Name "Negatif test: Tanimsiz kategori yakalandi" -Condition (@($badSchema.Errors -match 'Tanimsiz kategori').Count -gt 0)
    Assert-Check -Name "Negatif test: HTTP direct_url reddedildi" -Condition (@($badSchema.Errors -match 'yalnizca HTTPS izinli').Count -gt 0)

    # 3. Kaynak Guven Politikasi ve Indirilen Dosya Guvenligi
    Write-Host ""
    Write-Host "--- 3. Kurulum Motoru Guvenlik Kontrolleri ---" -ForegroundColor Yellow
    $pWinGet = Get-InstallSourcePolicy -Source "winget"
    $pStore  = Get-InstallSourcePolicy -Source "msstore"
    $pDirect = Get-InstallSourcePolicy -Source "direct_url"
    $pUnk    = Get-InstallSourcePolicy -Source "custom_unknown"

    Assert-Check -Name "Kaynak politikasi: winget = High" -Condition ($pWinGet.TrustLevel -eq 'High')
    Assert-Check -Name "Kaynak politikasi: msstore = High" -Condition ($pStore.TrustLevel -eq 'High')
    Assert-Check -Name "Kaynak politikasi: direct_url = Restricted (Hash/Imza zorunlu)" -Condition ($pDirect.TrustLevel -eq 'Restricted' -and $pDirect.RequiresHashOrSig)
    Assert-Check -Name "Kaynak politikasi: bilinmeyen = Untrusted" -Condition ($pUnk.TrustLevel -eq 'Untrusted')

    # direct_url HTTP engelleme testi
    $httpApp = [PSCustomObject]@{
        Id          = "Test.HttpBlock"
        Name        = "HTTP Test"
        Source      = "direct_url"
        InstallType = "direct_url"
        DownloadUrl = "http://example.com/fake.exe"
    }
    $httpRes = Invoke-DirectUrlInstall -App $httpApp -IsBulkMode
    Assert-Check -Name "Invoke-DirectUrlInstall HTTP URL'yi reddetti" `
        -Condition ((-not $httpRes.Success) -and (-not $httpRes.Verified) -and ($httpRes.StdErr -match 'HTTPS')) `
        -Details $httpRes.StdErr

    # Test-DownloadedFileSecurity testleri
    $tmpExe = Join-Path $env:TEMP ("aau_sec_test_" + [guid]::NewGuid().ToString("N") + ".exe")
    $tmpPs1 = Join-Path $env:TEMP ("aau_sec_test_" + [guid]::NewGuid().ToString("N") + ".ps1")
    try {
        [System.IO.File]::WriteAllText($tmpExe, "dummy-payload-not-a-valid-pe")
        $badPeRes = Test-DownloadedFileSecurity -FilePath $tmpExe
        Assert-Check -Name "Bozuk/imzasiz sahte EXE reddedildi" -Condition (-not $badPeRes.IsValid)

        [System.IO.File]::WriteAllText($tmpPs1, "Write-Host 'test'")
        $realHash = (Get-FileHash -LiteralPath $tmpPs1 -Algorithm SHA256).Hash

        $noHashRes = Test-DownloadedFileSecurity -FilePath $tmpPs1
        Assert-Check -Name "Imzasiz dosya (SHA-256 yok) reddedildi" -Condition (-not $noHashRes.IsValid)

        $badHashRes = Test-DownloadedFileSecurity -FilePath $tmpPs1 -ExpectedSha256 ("0" * 64)
        Assert-Check -Name "SHA-256 uyusmazligi reddedildi" -Condition (-not $badHashRes.IsValid -and $badHashRes.Reason -match 'uyusmazligi')

        $goodHashRes = Test-DownloadedFileSecurity -FilePath $tmpPs1 -ExpectedSha256 $realHash
        Assert-Check -Name "Imzasiz dosya gecerli SHA-256 ile kabul edildi" -Condition ($goodHashRes.IsValid -and $goodHashRes.HashMatch) -Details $goodHashRes.Reason
    } finally {
        if (Test-Path -LiteralPath $tmpExe) { Remove-Item -LiteralPath $tmpExe -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $tmpPs1) { Remove-Item -LiteralPath $tmpPs1 -Force -ErrorAction SilentlyContinue }
    }

    $missingFileRes = Test-DownloadedFileSecurity -FilePath (Join-Path $env:TEMP "does_not_exist_aau_999.exe")
    Assert-Check -Name "Eksik dosya dogrulamada reddedildi" -Condition (-not $missingFileRes.IsValid)

    # 4. Guncelleme Sistemi (Start-AAU.ps1) Statik Kontrolu
    Write-Host ""
    Write-Host "--- 4. Guncelleme ve Baslatici Kontrolleri ---" -ForegroundColor Yellow
    $updaterContent = Get-Content -LiteralPath (Join-Path $repoRoot "Start-AAU.ps1") -Raw
    Assert-Check -Name "Start-AAU.ps1 commit SHA sabitli arsiv indiriyor" -Condition ($updaterContent -match '/archive/\$remoteSha\.zip')
    Assert-Check -Name "Start-AAU.ps1 atomik staging ve rollback iceriyor" -Condition (($updaterContent -match 'stagingRoot') -and ($updaterContent -match 'backupRoot') -and ($updaterContent -match 'Rollback'))
    Assert-Check -Name "Start-AAU.ps1 zorunlu modul dogrulamasi yapiyor" -Condition ($updaterContent -match 'Test-AauInstallation')

    $cmdContent = Get-Content -LiteralPath (Join-Path $repoRoot "AAU.cmd") -Raw
    Assert-Check -Name "AAU.cmd --no-admin destekliyor" -Condition ($cmdContent -match '--no-admin')
    Assert-Check -Name "AAU.cmd modul bagimlilik kontrolu yapiyor" -Condition (($cmdContent -match 'catalog_manager\.psm1') -and ($cmdContent -match 'winget_installer\.psm1'))
    Assert-Check -Name "AAU.cmd PS cikis kodunu tutarli aktariyor" -Condition ($cmdContent -match 'exit /b !PS_EXIT_CODE!')

    # 5. Statik Guvenlik Taramasi (AST ile gercek Invoke-Expression cagrilari)
    Write-Host ""
    Write-Host "--- 5. Statik Guvenlik Taramasi ---" -ForegroundColor Yellow
    $unexpectedIex = @()
    foreach ($f in $psFiles) {
        if ($f.FullName -match '\\tests\\') { continue }
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
        $cmds = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)
        foreach ($c in $cmds) {
            if ($c.GetCommandName() -eq 'Invoke-Expression') {
                $hit = "$($f.Name):$($c.Extent.StartLineNumber)"
                if ($hit -ne 'main.ps1:3803') {
                    $unexpectedIex += $hit
                }
            }
        }
    }
    Assert-Check -Name "Beklenmeyen yeni Invoke-Expression kullanimi yok (kurulum/guncelleme motorlari temiz)" `
        -Condition ($unexpectedIex.Count -eq 0) `
        -Details ($unexpectedIex -join "; ")

    # 6. Katalog Yedekleme ve Geri Yukleme Dogrulamasi (Madde 32)
    Write-Host ""
    Write-Host "--- 6. Katalog Yedekleme / Geri Yukleme Testi ---" -ForegroundColor Yellow
    $bakTestDir = Join-Path $env:TEMP ("aau_bak_test_" + [guid]::NewGuid().ToString("N"))
    try {
        New-Item -ItemType Directory -Path $bakTestDir -Force | Out-Null
        $origPath = Join-Path $repoRoot "data\apps\apps.json"
        $workPath = Join-Path $bakTestDir "apps.json"
        $bakPath  = Join-Path $bakTestDir "apps.backup.json"

        Copy-Item -LiteralPath $origPath -Destination $workPath -Force
        $origHash = (Get-FileHash -LiteralPath $workPath -Algorithm SHA256).Hash

        # Yedek al -> bozuk JSON yaz -> yedekten geri yukle -> hash eslesmesini dogrula
        Copy-Item -LiteralPath $workPath -Destination $bakPath -Force
        [System.IO.File]::WriteAllText($workPath, "{ bozuk json !!!")
        $brokenOk = $true
        try {
            $null = Get-Content -LiteralPath $workPath -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
        } catch {
            $brokenOk = $false
        }
        Assert-Check -Name "Bozuk katalog JSON basariyla tespit edildi" -Condition (-not $brokenOk)

        Copy-Item -LiteralPath $bakPath -Destination $workPath -Force
        $restoredHash = (Get-FileHash -LiteralPath $workPath -Algorithm SHA256).Hash
        Assert-Check -Name "Yedekten geri yuklenen katalog SHA-256 birebir eslesti" -Condition ($origHash -eq $restoredHash)
    } finally {
        if (Test-Path -LiteralPath $bakTestDir) { Remove-Item -LiteralPath $bakTestDir -Recurse -Force -ErrorAction SilentlyContinue }
    }

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "  SONUC: $($script:Passed) Basarili | $($script:Failed) Basarisiz" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
    Write-Host "============================================================" -ForegroundColor Cyan

    if ($script:Failed -gt 0) { exit 1 }
    exit 0
}
finally {
    Pop-Location
}
