& {
    $ErrorActionPreference = "Stop"

    $repoOwner   = "ardaustunel55"
    $repoName    = "AAU_Kurulum_Asistani"
    $shaUrl      = "https://api.github.com/repos/$repoOwner/$repoName/commits/master"
    $installRoot = Join-Path $env:LOCALAPPDATA "AAU_Kurulum_Asistani"
    $parentDir   = Split-Path $installRoot -Parent
    $runId       = [guid]::NewGuid().ToString("N")
    $tempRoot    = Join-Path $env:TEMP ("AAU_Setup_" + $runId)
    $stagingRoot = Join-Path $parentDir ("AAU_Kurulum_Asistani.staging_" + $runId)
    $backupRoot  = Join-Path $parentDir ("AAU_Kurulum_Asistani.backup_" + $runId)
    $maxZipBytes = 100MB

    $requiredFiles = @(
        "AAU.cmd",
        "src\main.ps1",
        "data\apps\apps.json",
        "data\profiles\profiles.json",
        "modules\installer\catalog_manager.psm1",
        "modules\installer\winget_installer.psm1",
        "modules\installer\winget_check.psm1",
        "modules\installer\program_manager.psm1",
        "modules\installer\shortcut_manager.psm1",
        "modules\system\hardware_info.psm1",
        "modules\system\system_tools.psm1",
        "modules\system\post_format_tools.psm1"
    )

    function Start-AauApp {
        param([string]$RootDir)
        $cmdArgs = '/c call "{0}"' -f (Join-Path $RootDir "AAU.cmd")
        Start-Process -FilePath $env:ComSpec -ArgumentList $cmdArgs -WorkingDirectory $RootDir
    }

    function Test-AauInstallation {
        param([string]$RootDir)
        if (-not (Test-Path -LiteralPath $RootDir)) { return $false }
        foreach ($rel in $requiredFiles) {
            $full = Join-Path $RootDir $rel
            if (-not (Test-Path -LiteralPath $full)) {
                return $false
            }
        }
        return $true
    }

    function Get-MissingAauFiles {
        param([string]$RootDir)
        $missing = @()
        foreach ($rel in $requiredFiles) {
            $full = Join-Path $RootDir $rel
            if (-not (Test-Path -LiteralPath $full)) {
                $missing += $rel
            }
        }
        return $missing
    }

    function Get-RemoteMasterSha {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $resp = Invoke-RestMethod -Uri $shaUrl -Headers @{
                Accept       = "application/vnd.github.sha"
                "User-Agent" = "AAU-Kurulum-Asistani"
            } -TimeoutSec 10
            if ($resp -is [string] -and $resp.Trim() -match '^[0-9a-fA-F]{40}$') {
                return $resp.Trim().ToLowerInvariant()
            }
        } catch {}
        return $null
    }

    function Copy-DirectoryMerge {
        param(
            [string]$SourceDir,
            [string]$DestDir
        )
        if (-not (Test-Path -LiteralPath $SourceDir)) { return }
        if (-not (Test-Path -LiteralPath $DestDir)) {
            New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
        }
        Get-ChildItem -LiteralPath $SourceDir -Force | ForEach-Object {
            $target = Join-Path $DestDir $_.Name
            if ($_.PSIsContainer) {
                Copy-DirectoryMerge -SourceDir $_.FullName -DestDir $target
            } else {
                Copy-Item -LiteralPath $_.FullName -Destination $target -Force
            }
        }
    }

    $swapped = $false

    try {
        Write-Host ""
        Write-Host "====================================" -ForegroundColor Cyan
        Write-Host "       AAU KURULUM ASISTANI" -ForegroundColor Cyan
        Write-Host "====================================" -ForegroundColor Cyan

        $isInstalled = Test-AauInstallation -RootDir $installRoot
        $commitFile  = Join-Path $installRoot ".aau_commit"
        $localSha    = if (Test-Path -LiteralPath $commitFile) {
            (Get-Content -LiteralPath $commitFile -Raw -ErrorAction SilentlyContinue).Trim().ToLowerInvariant()
        } else { "" }

        $remoteSha = Get-RemoteMasterSha

        if ($isInstalled -and $remoteSha -and ($localSha -eq $remoteSha)) {
            Write-Host "[OK] AAU guncel surumde ($($remoteSha.Substring(0, 7)))." -ForegroundColor Green
            Write-Host "[INFO] Uygulama baslatiliyor..." -ForegroundColor Cyan
            Start-AauApp -RootDir $installRoot
            return
        }

        if ($isInstalled -and -not $remoteSha) {
            Write-Host "[UYARI] GitHub surum bilgisi alinamadi. Mevcut kurulum baslatiliyor..." -ForegroundColor Yellow
            Start-AauApp -RootDir $installRoot
            return
        }

        if ($isInstalled) {
            Write-Host "[INFO] Yeni guncelleme bulundu, dogrulanabilir arsiv indiriliyor..." -ForegroundColor Yellow
        } elseif (Test-Path -LiteralPath $installRoot) {
            $missing = Get-MissingAauFiles -RootDir $installRoot
            throw "Kurulum klasoru mevcut ancak bazi dosyalar eksik ($($missing -join ', ')). Guvenlik nedeniyle uzerine yazilmadi: $installRoot"
        } else {
            Write-Host "[INFO] GitHub deposuna baglaniliyor..." -ForegroundColor Yellow
        }

        if (-not $remoteSha) {
            throw "GitHub commit SHA bilgisi alinamadi. Guncelleme guvenlik nedeniyle durduruldu."
        }

        # Commit SHA ile birebir eslesen HTTPS arsiv URL'si
        $repoUrl = "https://github.com/$repoOwner/$repoName/archive/$remoteSha.zip"

        New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null

        $zipPath     = Join-Path $tempRoot "AAU_$($remoteSha.Substring(0, 12)).zip"
        $extractPath = Join-Path $tempRoot "Extract"

        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $prevProg = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'
        try {
            Invoke-WebRequest -Uri $repoUrl -OutFile $zipPath -UseBasicParsing -TimeoutSec 120 -MaximumRedirection 5 -ErrorAction Stop
        } finally {
            $ProgressPreference = $prevProg
        }

        if (-not (Test-Path -LiteralPath $zipPath)) {
            throw "Indirilen arsiv dosyasi olusturulamadi."
        }
        $zipSize = (Get-Item -LiteralPath $zipPath).Length
        if ($zipSize -le 0 -or $zipSize -gt $maxZipBytes) {
            throw "Indirilen arsiv boyutu gecersiz ($zipSize bayt)."
        }

        $zipSha256 = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256 -ErrorAction Stop).Hash
        Write-Host "[INFO] Arsiv SHA-256: $zipSha256" -ForegroundColor DarkGray

        Write-Host "[INFO] Proje arsivi aciliyor ve butunluk kontrol ediliyor..." -ForegroundColor Yellow
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractPath -Force

        $projectFolder = Get-ChildItem -LiteralPath $extractPath -Directory |
            Where-Object { Test-AauInstallation -RootDir $_.FullName } |
            Select-Object -First 1

        if (-not $projectFolder) {
            throw "Indirilen arsivde zorunlu AAU dosyalari veya modulleri eksik."
        }

        # Atomik staging klasorunu hazirla (eski dosyalarin kalintisi olmadan temiz kopya)
        New-Item -ItemType Directory -Path $stagingRoot -Force | Out-Null
        Copy-DirectoryMerge -SourceDir $projectFolder.FullName -DestDir $stagingRoot

        # Mevcut kurulum varsa kullanici verilerini ve yedekleri koru
        if ($isInstalled) {
            Write-Host "[INFO] Kullanici verileri, loglar ve yedekler korunuyor..." -ForegroundColor Yellow

            foreach ($keepDir in @("logs", "reports")) {
                $srcKeep = Join-Path $installRoot $keepDir
                $dstKeep = Join-Path $stagingRoot $keepDir
                if (Test-Path -LiteralPath $srcKeep) {
                    Copy-DirectoryMerge -SourceDir $srcKeep -DestDir $dstKeep
                }
            }

            # Yerel yonetici paneli dosyalari varsa koru
            $localAdminCmd = Join-Path $installRoot "AAU_Admin.cmd"
            if (Test-Path -LiteralPath $localAdminCmd) {
                Copy-Item -LiteralPath $localAdminCmd -Destination (Join-Path $stagingRoot "AAU_Admin.cmd") -Force
            }
            $localAdminDir = Join-Path $installRoot "modules\admin"
            if (Test-Path -LiteralPath $localAdminDir) {
                Copy-DirectoryMerge -SourceDir $localAdminDir -DestDir (Join-Path $stagingRoot "modules\admin")
            }

            # Mevcut data/backups klasorunu koru
            $srcBackups = Join-Path $installRoot "data\backups"
            $dstBackups = Join-Path $stagingRoot "data\backups"
            if (Test-Path -LiteralPath $srcBackups) {
                Copy-DirectoryMerge -SourceDir $srcBackups -DestDir $dstBackups
            }
            if (-not (Test-Path -LiteralPath $dstBackups)) {
                New-Item -ItemType Directory -Path $dstBackups -Force | Out-Null
            }

            # Kullanicinin degistirdigi katalog/profil dosyalarini guncelleme oncesi yedekle
            $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
            foreach ($relData in @("data\apps\apps.json", "data\profiles\profiles.json", "config\settings.json")) {
                $oldData = Join-Path $installRoot $relData
                $newData = Join-Path $stagingRoot $relData
                if ((Test-Path -LiteralPath $oldData) -and (Test-Path -LiteralPath $newData)) {
                    $oldHash = (Get-FileHash -LiteralPath $oldData -Algorithm SHA256).Hash
                    $newHash = (Get-FileHash -LiteralPath $newData -Algorithm SHA256).Hash
                    if ($oldHash -ne $newHash) {
                        $bakName = "{0}_pre_update_{1}.json" -f ([System.IO.Path]::GetFileNameWithoutExtension($oldData)), $stamp
                        Copy-Item -LiteralPath $oldData -Destination (Join-Path $dstBackups $bakName) -Force
                    }
                }
            }

            # data altinda yeni arsivde olmayan ek kullanici klasor/dosyalarini tasi
            $srcDataRoot = Join-Path $installRoot "data"
            $dstDataRoot = Join-Path $stagingRoot "data"
            if (Test-Path -LiteralPath $srcDataRoot) {
                Get-ChildItem -LiteralPath $srcDataRoot -Force | Where-Object { $_.Name -ne "backups" } | ForEach-Object {
                    $dstItem = Join-Path $dstDataRoot $_.Name
                    if (-not (Test-Path -LiteralPath $dstItem)) {
                        Copy-Item -LiteralPath $_.FullName -Destination $dstItem -Recurse -Force
                    }
                }
            }
        }

        # Staging icindeki tum zorunlu dosyalari tekrar dogrula
        if (-not (Test-AauInstallation -RootDir $stagingRoot)) {
            $missingStaged = Get-MissingAauFiles -RootDir $stagingRoot
            throw "Staging dogrulamasi basarisiz! Eksik dosyalar: $($missingStaged -join ', ')"
        }

        Set-Content -LiteralPath (Join-Path $stagingRoot ".aau_commit") -Value $remoteSha -Encoding ASCII -Force

        # Atomik degisim + Rollback korumasi
        if (Test-Path -LiteralPath $installRoot) {
            Move-Item -LiteralPath $installRoot -Destination $backupRoot -Force
        }
        $swapped = $true
        Move-Item -LiteralPath $stagingRoot -Destination $installRoot -Force

        if (-not (Test-AauInstallation -RootDir $installRoot)) {
            throw "Kurulum sonrasi modul dogrulamasi basarisiz oldu."
        }

        # Basarili gecis sonrasi yedek klasorunu temizle
        if (Test-Path -LiteralPath $backupRoot) {
            Remove-Item -LiteralPath $backupRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
        $swapped = $false

        Write-Host "[OK] AAU basariyla guncellendi ($($remoteSha.Substring(0, 7)))." -ForegroundColor Green
        Write-Host "[INFO] Uygulama baslatiliyor..." -ForegroundColor Cyan
        Start-AauApp -RootDir $installRoot
    }
    catch {
        Write-Host ""
        Write-Host "[HATA] $($_.Exception.Message)" -ForegroundColor Red

        # Hata durumunda eski surume otomatik geri don (Rollback)
        if ($swapped -and (Test-Path -LiteralPath $backupRoot)) {
            try {
                Write-Host "[INFO] Eski surume geri donuluyor (Rollback)..." -ForegroundColor Yellow
                if (Test-Path -LiteralPath $installRoot) {
                    Remove-Item -LiteralPath $installRoot -Recurse -Force -ErrorAction SilentlyContinue
                }
                Move-Item -LiteralPath $backupRoot -Destination $installRoot -Force
                Write-Host "[OK] Eski surum basariyla geri yuklendi." -ForegroundColor Green
            } catch {
                Write-Host "[KRITIK] Rollback basarisiz! Yedek konum: $backupRoot" -ForegroundColor Red
            }
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $stagingRoot) {
            Remove-Item -LiteralPath $stagingRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
