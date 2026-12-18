<#
.SYNOPSIS
    AAU Kurulum Asistani - WinGet Kontrol Modulu
.DESCRIPTION
    WinGet yuklu mu kontrol eder, surum bilgisini alir, paket
    kaynaklarini ve internet baglantisini denetler. Kaynak yenileme ve
    sifirlama fonksiyonlari sunar.
.NOTES
    PowerShell 5.1 uyumlu.
#>

# ============================================================================
# YARDIMCI - Loglama yedek stub
# ============================================================================
if (-not (Get-Command "Write-LogInfo" -ErrorAction SilentlyContinue)) {
    function Write-LogInfo    { param([string]$m) }
    function Write-LogWarn    { param([string]$m) }
    function Write-LogError   { param([string]$m) }
    function Write-LogSuccess { param([string]$m) }
}

# ============================================================================
# TEST-WINGETAVAILABLE
# ============================================================================
function Test-WinGetAvailable {
<#
.SYNOPSIS
    WinGet komut satirinin kullanilabilir olup olmadigini dondurur.
.OUTPUTS
    [bool] $true / $false
#>
    try {
        $exe = Get-Command "winget.exe" -ErrorAction SilentlyContinue
        if (-not $exe) {
            Write-LogWarn "WinGet bulunamadi (Get-Command)."
            return $false
        }
        $null = & winget.exe --version 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-LogWarn "WinGet bulundu ancak --version basarisiz (ExitCode: $LASTEXITCODE)."
            return $false
        }
        Write-LogInfo "WinGet kullanilabilir."
        return $true
    } catch {
        Write-LogError "WinGet kontrol hatasi: $($_.Exception.Message)"
        return $false
    }
}

# ============================================================================
# GET-WINGETINFO
# ============================================================================
function Get-WinGetInfo {
<#
.SYNOPSIS
    WinGet hakkinda kapsamli durum ve kaynak bilgilerini dondurur.
.OUTPUTS
    [hashtable]
#>
    $info = @{
        IsAvailable        = $false
        Version            = "Bilgi alinamadi"
        Path               = "Bilgi alinamadi"
        Sources            = @()
        HasWingetSource    = $false
        HasMsStoreSource   = $false
        AppInstallerStatus = "Bilgi alinamadi"
        InternetAvailable  = $false
    }

    # Internet kontrolu
    try {
        $info.InternetAvailable = Test-Connection -ComputerName "www.microsoft.com" -Count 1 -Quiet -ErrorAction Stop
    } catch {
        try {
            $null = [System.Net.Dns]::GetHostAddresses("www.microsoft.com")
            $info.InternetAvailable = $true
        } catch {
            $info.InternetAvailable = $false
        }
    }

    try {
        # 1. winget.exe konum kontrolu
        $exe = Get-Command "winget.exe" -ErrorAction SilentlyContinue
        if (-not $exe) {
            $info.AppInstallerStatus = "WinGet bulunamadi"
            Write-LogWarn "WinGet sisteme yuklu degil."
            return $info
        }
        $info.Path = $exe.Source

        # 2. Surum bilgisi
        $ver = & winget.exe --version 2>$null
        if ($LASTEXITCODE -eq 0 -and $ver) {
            $info.Version = ($ver | Out-String).Trim()
            $info.IsAvailable = $true
        } else {
            $info.AppInstallerStatus = "winget.exe calistirildi ancak surum alinamadi."
            return $info
        }

        # 3. App Installer bilesenini kontrol et
        try {
            $appx = Get-AppxPackage -Name "Microsoft.DesktopAppInstaller" -ErrorAction SilentlyContinue
            if ($appx) {
                $info.AppInstallerStatus = "Yuklu (Surum: $($appx.Version))"
            } else {
                $info.AppInstallerStatus = "App Installer paketi bulunamadi."
            }
        } catch {
            $info.AppInstallerStatus = "Kontrol edilemedi"
        }

        # 4. Kaynak listesi
        try {
            $srcLines = & winget.exe source list 2>$null
            if ($LASTEXITCODE -eq 0 -and $srcLines) {
                $parsed = @()
                $started = $false
                foreach ($line in $srcLines) {
                    $l = $line.Trim()
                    if (-not $l) { continue }
                    if ($l -match '^-+') { $started = $true; continue }
                    if ($started -and $l.Length -gt 2) {
                        $parts = $l -split '\s{2,}'
                        if ($parts.Count -ge 2) {
                            $srcObj = [PSCustomObject]@{
                                Name = $parts[0].Trim()
                                Url  = $parts[1].Trim()
                            }
                            $parsed += $srcObj
                            if ($srcObj.Name -ieq "winget") { $info.HasWingetSource = $true }
                            if ($srcObj.Name -ieq "msstore") { $info.HasMsStoreSource = $true }
                        }
                    }
                }
                $info.Sources = $parsed
            }
        } catch {
            Write-LogWarn "WinGet kaynak listesi alinamadi."
        }

        Write-LogSuccess "WinGet bilgileri basariyla alindi (Surum: $($info.Version))."
    } catch {
        Write-LogError "WinGet bilgi toplama hatasi: $($_.Exception.Message)"
    }

    return $info
}

# ============================================================================
# SHOW-WINGETSTATUS
# ============================================================================
function Show-WinGetStatus {
<#
.SYNOPSIS
    WinGet durum bilgilerini konsola gosterir ve interaktif kaynak yenileme sunar.
#>
    Write-LogInfo "WinGet durum kontrolu baslatildi."

    Write-Host ""
    Write-Host "  WINGET VE PAKET KAYNAKLARI KONTROLU" -ForegroundColor Green
    Write-Host ("  " + ("-" * 60)) -ForegroundColor DarkCyan
    Write-Host ""

    $info = Get-WinGetInfo

    if (-not $info.IsAvailable) {
        Show-WinGetNotFoundMessage
        return
    }

    # Internet durumu
    Write-Host "    Internet Baglantisi: " -ForegroundColor DarkCyan -NoNewline
    if ($info.InternetAvailable) {
        Write-Host "Aktif (Baglanti Basarili)" -ForegroundColor Green
    } else {
        Write-Host "Baglanti Yok veya Sinirli" -ForegroundColor Red
    }

    # WinGet durumu
    Write-Host "    WinGet Durumu      : " -ForegroundColor DarkCyan -NoNewline
    Write-Host "Kullanilabilir (Hazir)" -ForegroundColor Green

    # Surum
    Write-Host "    WinGet Surumu      : " -ForegroundColor DarkCyan -NoNewline
    Write-Host "$($info.Version)" -ForegroundColor White

    # Konum
    Write-Host "    Uygulama Konumu    : " -ForegroundColor DarkCyan -NoNewline
    Write-Host "$($info.Path)" -ForegroundColor White

    # App Installer
    Write-Host "    App Installer      : " -ForegroundColor DarkCyan -NoNewline
    Write-Host "$($info.AppInstallerStatus)" -ForegroundColor White

    # Kaynaklar
    Write-Host ""
    Write-Host "    Kullanilabilir Paket Kaynaklari:" -ForegroundColor DarkCyan
    if ($info.Sources -and $info.Sources.Count -gt 0) {
        foreach ($src in $info.Sources) {
            $isStore = ($src.Name -ieq "msstore")
            $color = if ($isStore) { [ConsoleColor]::Cyan } else { [ConsoleColor]::Green }
            Write-Host "      [+] " -ForegroundColor $color -NoNewline
            Write-Host "$($src.Name)".PadRight(10) -ForegroundColor White -NoNewline
            Write-Host " : $($src.Url)" -ForegroundColor DarkCyan
        }
    } else {
        Write-Host "      [!] Hicbir paket kaynagi tanimli degil!" -ForegroundColor Red
    }

    # Ozel Kaynak Kontrolleri
    Write-Host ""
    Write-Host "    Kaynak Dogrulama:" -ForegroundColor DarkCyan
    Write-Host "      - WinGet Topluluk Deposu : " -ForegroundColor DarkCyan -NoNewline
    if ($info.HasWingetSource) { Write-Host "Aktif" -ForegroundColor Green } else { Write-Host "Eksik" -ForegroundColor Red }

    Write-Host "      - Microsoft Store        : " -ForegroundColor DarkCyan -NoNewline
    if ($info.HasMsStoreSource) { Write-Host "Aktif" -ForegroundColor Green } else { Write-Host "Eksik" -ForegroundColor Red }

    # Komut testi
    Write-Host ""
    Write-Host "    Komut Satiri Testi : " -ForegroundColor DarkCyan -NoNewline
    try {
        $null = & winget.exe --version 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "Basarili (winget.exe sorunsuz calisiyor)" -ForegroundColor Green
        } else {
            Write-Host "Basarisiz (ExitCode: $LASTEXITCODE)" -ForegroundColor Red
        }
    } catch {
        Write-Host "Basarisiz ($($_.Exception.Message))" -ForegroundColor Red
    }

    Write-Host ""
    Write-Host ("  " + ("-" * 60)) -ForegroundColor DarkCyan
    Write-Host "  ISLEMLER:" -ForegroundColor DarkCyan
    Write-Host "    [1] Paket Kaynaklarini Guncelle (winget source update)" -ForegroundColor Yellow
    Write-Host "    [2] Paket Kaynaklarini Sifirla (winget source reset --force)" -ForegroundColor Yellow
    Write-Host "    [0] Tamam / Menuye Don" -ForegroundColor White
    Write-Host ""
    Write-Host "  Seciminiz [1, 2 veya 0=Geri]: " -ForegroundColor Yellow -NoNewline
    $sChoice = Read-Host
    if ($sChoice -eq "1") {
        Write-Host ""
        Write-Host "  Paket kaynaklari guncelleniyor, lutfen bekleyin..." -ForegroundColor Yellow
        try {
            $null = & winget.exe source update 2>&1
            Write-Host "  [BASARILI] Paket kaynaklari basariyla guncellendi!" -ForegroundColor Green
            Write-LogSuccess "WinGet kaynaklari guncellendi."
        } catch {
            Write-Host "  [HATA] Kaynak guncelleme hatasi: $($_.Exception.Message)" -ForegroundColor Red
        }
    } elseif ($sChoice -eq "2") {
        Write-Host ""
        Write-Host "  Paket kaynaklari sifirlaniyor..." -ForegroundColor Yellow
        try {
            $null = & winget.exe source reset --force 2>&1
            Write-Host "  [BASARILI] Paket kaynaklari varsayilana sifirlandi!" -ForegroundColor Green
            Write-LogSuccess "WinGet kaynaklari sifirlandi."
        } catch {
            Write-Host "  [HATA] Kaynak sifirlama hatasi: $($_.Exception.Message)" -ForegroundColor Red
        }
    }

    Write-LogSuccess "WinGet durum kontrolu tamamlandi."
}

# ============================================================================
# SHOW-WINGETNOTFOUNDMESSAGE
# ============================================================================
function Show-WinGetNotFoundMessage {
<#
.SYNOPSIS
    WinGet bulunamadiginda kullaniciya yonlendirme mesaji gosterir.
#>
    Write-LogWarn "WinGet bulunamadi - kullaniciya bilgi mesaji gosteriliyor."

    Write-Host ""
    Write-Host "    [!] WinGet Bu Sistemde Bulunamadi" -ForegroundColor Red
    Write-Host ""
    Write-Host "    WinGet (Windows Package Manager), Windows uzerinden" -ForegroundColor White
    Write-Host "    uygulama kurulumu yapabilmek icin gereklidir." -ForegroundColor White
    Write-Host ""
    Write-Host "    Kurulum Yontemleri:" -ForegroundColor Green
    Write-Host "      1. Microsoft Store'dan 'App Installer' uygulamasini" -ForegroundColor White
    Write-Host "         guncelleyin veya yukleyin." -ForegroundColor White
    Write-Host ""
    Write-Host "      2. GitHub uzerinden indirin:" -ForegroundColor White
    Write-Host "         https://github.com/microsoft/winget-cli/releases" -ForegroundColor DarkCyan
    Write-Host ""
    Write-Host "      3. PowerShell ile yukleyin (Yonetici gerekli):" -ForegroundColor White
    Write-Host "         Add-AppxPackage -RegisterByFamilyName" -ForegroundColor DarkCyan
    Write-Host "         Microsoft.DesktopAppInstaller_8wekyb3d8bbwe" -ForegroundColor DarkCyan
    Write-Host ""
    Write-Host "    [BILGI] WinGet olmadan uygulama katalogu" -ForegroundColor DarkCyan
    Write-Host "            goruntulenebilir ancak kurulum yapilamaz." -ForegroundColor DarkCyan
    Write-Host ""
}

# ============================================================================
# CONVERTTO-NORMALIZEDWINGETVERSION
# ============================================================================
function ConvertTo-NormalizedWinGetVersion {
<#
.SYNOPSIS
    Surum dizgisini (ornegin 'v1.30.320' veya '1.30.320.0') karsilastirilabilir [version] nesnesine donusturur.
.OUTPUTS
    [version] veya $null
#>
    param([string]$VersionString)

    if ([string]::IsNullOrWhiteSpace($VersionString)) { return $null }
    $trimmed = $VersionString.Trim()
    if ($trimmed -notmatch '(\d+(?:\.\d+){1,3})') { return $null }

    $parts = @($matches[1].Split('.') | ForEach-Object { [int]$_ })
    while ($parts.Count -lt 4) { $parts += 0 }
    return [version]::new($parts[0], $parts[1], $parts[2], $parts[3])
}

# ============================================================================
# GET-WINGETLATESTRELEASE
# ============================================================================
function Get-WinGetLatestRelease {
<#
.SYNOPSIS
    GitHub microsoft/winget-cli deposundan en son kararli WinGet surumunu ve MSIX/hash baglantilarini alir.
.OUTPUTS
    [PSCustomObject]
#>
    param([int]$TimeoutSeconds = 6)

    $info = [PSCustomObject]@{
        Success     = $false
        TagName     = ""
        Version     = $null
        BundleUrl   = ""
        BundleName  = ""
        HashUrl     = ""
        PublishedAt = ""
        Error       = ""
    }

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $uri = "https://api.github.com/repos/microsoft/winget-cli/releases/latest"
        $headers = @{
            "User-Agent" = "AAU-Kurulum-Asistani"
            "Accept"     = "application/vnd.github+json"
        }
        $rel = Invoke-RestMethod -Uri $uri -Headers $headers -TimeoutSec $TimeoutSeconds -ErrorAction Stop
        if (-not $rel -or -not $rel.tag_name) {
            $info.Error = "GitHub yanitinda surum etiketi bulunamadi."
            return $info
        }

        $parsedVer = ConvertTo-NormalizedWinGetVersion -VersionString "$($rel.tag_name)"
        if (-not $parsedVer) {
            $info.Error = "Surum etiketi ayristirilamadi: $($rel.tag_name)"
            return $info
        }

        $bundleAsset = $rel.assets | Where-Object {
            $_.name -match '^Microsoft\.DesktopAppInstaller_.*\.msixbundle$'
        } | Select-Object -First 1

        if ($bundleAsset) {
            $bundleUrl = "$($bundleAsset.browser_download_url)"
            if ($bundleUrl -match '^https://github\.com/microsoft/winget-cli/releases/download/') {
                $info.BundleUrl  = $bundleUrl
                $info.BundleName = "$($bundleAsset.name)"
            }
            $baseName = [System.IO.Path]::GetFileNameWithoutExtension("$($bundleAsset.name)")
            $hashAsset = $rel.assets | Where-Object { $_.name -ieq "$baseName.txt" } | Select-Object -First 1
            if ($hashAsset) {
                $hashUrl = "$($hashAsset.browser_download_url)"
                if ($hashUrl -match '^https://github\.com/microsoft/winget-cli/releases/download/') {
                    $info.HashUrl = $hashUrl
                }
            }
        }

        $info.Success     = $true
        $info.TagName     = "$($rel.tag_name)".Trim()
        $info.Version     = $parsedVer
        $info.PublishedAt = "$($rel.published_at)"
    } catch {
        $info.Error = $_.Exception.Message
        Write-LogWarn "WinGet son surum bilgisi alinamadi: $($info.Error)"
    }

    return $info
}

# ============================================================================
# INVOKE-WINGETAUTOUPDATE
# ============================================================================
function Invoke-WinGetAutoUpdate {
<#
.SYNOPSIS
    WinGet surumunu kontrol eder; kurulu degilse veya guncel degilse otomatik olarak gunceller.
.DESCRIPTION
    Oncelikle microsoft/winget-cli GitHub releases/latest uzerinden en son kararli surumu denetler.
    Guncelleme gerekiyorsa resmi .msixbundle paketini SHA-256 butunluk dogrulamasiyla indirip kurar.
    Basarisiz olursa mevcut sistemde 'winget upgrade --id Microsoft.AppInstaller' yedek yontemini dener.
    Offline veya GitHub API erisim hatasinda programin acilisini engellemez.
.OUTPUTS
    [PSCustomObject]
#>
    param(
        [switch]$CheckOnly,
        [switch]$Quiet,
        [int]$TimeoutSeconds = 6
    )

    $result = [PSCustomObject]@{
        Status        = "Unknown"
        IsInstalled   = $false
        Updated       = $false
        LocalVersion  = ""
        LatestVersion = ""
        LatestTag     = ""
        NewVersion    = ""
        Method        = ""
        Error         = ""
    }

    if ($env:AAU_SKIP_WINGET_UPDATE -eq "1") {
        $result.Status = "Skipped"
        Write-LogInfo "WinGet otomatik guncelleme kontrolu atlandi (AAU_SKIP_WINGET_UPDATE=1)."
        return $result
    }

    # 1. Yerel WinGet surumunu tespit et
    $localVer = $null
    $exe = Get-Command "winget.exe" -ErrorAction SilentlyContinue
    if ($exe) {
        try {
            $rawVer = & winget.exe --version 2>$null
            if ($LASTEXITCODE -eq 0 -and $rawVer) {
                $verText = ($rawVer | Out-String).Trim()
                $localVer = ConvertTo-NormalizedWinGetVersion -VersionString $verText
                if ($localVer) {
                    $result.IsInstalled  = $true
                    $result.LocalVersion = $verText
                }
            }
        } catch {
            Write-LogWarn "Yerel WinGet surumu okunamadi: $($_.Exception.Message)"
        }
    }

    # 2. GitHub uzerinden en son kararli surumu kontrol et
    if (-not $Quiet) {
        Write-Host "  [*] WinGet surumu kontrol ediliyor..." -ForegroundColor Cyan
    }
    $latest = Get-WinGetLatestRelease -TimeoutSeconds $TimeoutSeconds

    if (-not $latest.Success) {
        $result.Error = $latest.Error
        if ($result.IsInstalled) {
            $result.Status = "CheckFailed"
            Write-LogWarn "WinGet guncelleme kontrolu yapilamadi ($($latest.Error)). Mevcut surumle devam ediliyor: $($result.LocalVersion)"
            if (-not $Quiet) {
                Write-Host "  [UYARI] WinGet guncelleme kontrolu yapilamadi (baglanti/API hatasi)." -ForegroundColor Yellow
                Write-Host "          Mevcut surum ile devam ediliyor: $($result.LocalVersion)" -ForegroundColor DarkCyan
            }
        } else {
            $result.Status = "MissingOffline"
            Write-LogError "WinGet kurulu degil ve GitHub'a erisilemedi: $($latest.Error)"
            if (-not $Quiet) {
                Write-Host "  [HATA] WinGet kurulu degil ve cevrimici surum bilgisi alinamadi." -ForegroundColor Red
            }
        }
        return $result
    }

    $result.LatestTag     = $latest.TagName
    $result.LatestVersion = "$($latest.Version.Major).$($latest.Version.Minor).$($latest.Version.Build)"

    # 3. Surum karsilastirmasi
    if ($result.IsInstalled -and $localVer -and ($localVer -ge $latest.Version)) {
        $result.Status = "UpToDate"
        Write-LogSuccess "WinGet guncel: $($result.LocalVersion) (En son kararli: $($latest.TagName))."
        if (-not $Quiet) {
            Write-Host "  [OK] WinGet guncel ($($result.LocalVersion))." -ForegroundColor Green
        }
        return $result
    }

    # 4. Guncelleme veya kurulum gerekiyor
    if ($CheckOnly) {
        $result.Status = if ($result.IsInstalled) { "UpdateAvailable" } else { "Missing" }
        Write-LogInfo "WinGet durumu ($($result.Status)): Yerel=$($result.LocalVersion) | Son=$($result.LatestTag)"
        return $result
    }

    if (-not $Quiet) {
        if ($result.IsInstalled) {
            Write-Host "  [BILGI] WinGet guncel degil! (Mevcut: $($result.LocalVersion) -> Yeni: $($result.LatestTag))" -ForegroundColor Yellow
            Write-Host "  [*] WinGet otomatik olarak guncelleniyor, lutfen bekleyin..." -ForegroundColor Cyan
        } else {
            Write-Host "  [BILGI] WinGet kurulu degil. Son surum kuruluyor ($($result.LatestTag))..." -ForegroundColor Yellow
        }
    }
    Write-LogInfo "WinGet otomatik guncelleme baslatildi (Yerel: $($result.LocalVersion) -> Hedef: $($result.LatestTag))."

    $tempDir = Join-Path $env:TEMP ("AAU_WinGetUpdate_" + [guid]::NewGuid().ToString("N"))
    $updateSucceeded = $false
    $lastErr = ""

    # Yontem 1: Resmi GitHub .msixbundle + SHA-256 dogrulamasi + Add-AppxPackage
    if ($latest.BundleUrl) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
            $bundleFile = Join-Path $tempDir $latest.BundleName

            if (-not $Quiet) {
                Write-Host "  [*] Resmi paket indiriliyor ($($latest.BundleName))..." -ForegroundColor DarkCyan
            }
            $prevProg = $ProgressPreference
            $ProgressPreference = 'SilentlyContinue'
            try {
                Invoke-WebRequest -Uri $latest.BundleUrl -OutFile $bundleFile -UseBasicParsing -ErrorAction Stop
            } finally {
                $ProgressPreference = $prevProg
            }

            if (-not (Test-Path -LiteralPath $bundleFile) -or ((Get-Item -LiteralPath $bundleFile).Length -le 0)) {
                throw "Indirilen WinGet paketi bos veya olusturulamadi."
            }

            # SHA-256 butunluk dogrulamasi (resmi .txt dosyasi varsa zorunlu)
            if ($latest.HashUrl) {
                if (-not $Quiet) {
                    Write-Host "  [*] SHA-256 butunluk dogrulamasi yapiliyor..." -ForegroundColor DarkCyan
                }
                $expectedRaw = Invoke-RestMethod -Uri $latest.HashUrl -Headers @{ "User-Agent" = "AAU-Kurulum-Asistani" } -TimeoutSec $TimeoutSeconds -ErrorAction Stop
                $expectedHash = ("$expectedRaw").Trim().ToUpperInvariant()
                if ($expectedHash -notmatch '^[0-9A-F]{64}$') {
                    throw "Resmi SHA-256 ozet dosyasi gecersiz formatta."
                }
                $actualHash = (Get-FileHash -LiteralPath $bundleFile -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
                if ($actualHash -ne $expectedHash) {
                    throw "SHA-256 dogrulamasi basarisiz! Beklenen: $expectedHash | Hesaplanan: $actualHash"
                }
                Write-LogSuccess "WinGet MSIX paketi SHA-256 dogrulamasindan gecti."
            }

            if (-not $Quiet) {
                Write-Host "  [*] WinGet kuruluyor (Add-AppxPackage)..." -ForegroundColor DarkCyan
            }
            Add-AppxPackage -Path $bundleFile -ErrorAction Stop
            Start-Sleep -Milliseconds 500
            $result.Method = "GitHub-MSIX"
            $updateSucceeded = $true
        } catch {
            $lastErr = $_.Exception.Message
            Write-LogWarn "GitHub MSIX ile WinGet guncelleme basarisiz: $lastErr"
        } finally {
            if (Test-Path -LiteralPath $tempDir) {
                Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # Yontem 2 (Yedek): WinGet kuruluysa Microsoft.AppInstaller uzerinden yukseltmeyi dene
    if (-not $updateSucceeded -and $result.IsInstalled) {
        try {
            if (-not $Quiet) {
                Write-Host "  [*] Yedek yontem deneniyor (winget upgrade Microsoft.AppInstaller)..." -ForegroundColor Yellow
            }
            $upgradeArgs = @(
                'upgrade',
                '--id', 'Microsoft.AppInstaller',
                '--exact',
                '--source', 'winget',
                '--accept-package-agreements',
                '--accept-source-agreements',
                '--disable-interactivity'
            )
            $null = & winget.exe @upgradeArgs 2>&1
            if ($LASTEXITCODE -eq 0) {
                $result.Method = "WinGet-Upgrade"
                $updateSucceeded = $true
            } else {
                $lastErr = "winget upgrade cikis kodu: $LASTEXITCODE"
                Write-LogWarn "Yedek winget upgrade basarisiz: $lastErr"
            }
        } catch {
            $lastErr = $_.Exception.Message
            Write-LogWarn "Yedek winget upgrade hatasi: $lastErr"
        }
    }

    # 5. Guncelleme sonrasi surumu yeniden dogrula
    $newVer = $null
    $newVerText = ""
    try {
        $exeAfter = Get-Command "winget.exe" -ErrorAction SilentlyContinue
        if ($exeAfter) {
            $rawAfter = & winget.exe --version 2>$null
            if ($LASTEXITCODE -eq 0 -and $rawAfter) {
                $newVerText = ($rawAfter | Out-String).Trim()
                $newVer = ConvertTo-NormalizedWinGetVersion -VersionString $newVerText
            }
        }
    } catch {}

    $isActuallyUpdated = $updateSucceeded -and $newVer -and (
        ($newVer -ge $latest.Version) -or
        ($localVer -and ($newVer -gt $localVer)) -or
        ((-not $result.IsInstalled) -and $newVer)
    )

    if ($isActuallyUpdated) {
        $result.Status      = "Updated"
        $result.Updated     = $true
        $result.IsInstalled = $true
        $result.NewVersion  = $newVerText
        # Guncelleme sonrasi paket kaynaklarini tazele
        try { $null = & winget.exe source update 2>&1 } catch {}
        Write-LogSuccess "WinGet basariyla guncellendi: $($result.LocalVersion) -> $newVerText (Yontem: $($result.Method))."
        if (-not $Quiet) {
            Write-Host "  [BASARILI] WinGet guncellendi: $newVerText" -ForegroundColor Green
        }
    } else {
        $result.Status = "UpdateFailed"
        $result.Error  = $lastErr
        Write-LogError "WinGet otomatik guncelleme tamamlanamadi: $lastErr"
        if (-not $Quiet) {
            Write-Host "  [UYARI] WinGet otomatik guncellenemedi: $lastErr" -ForegroundColor Red
            Write-Host "          Microsoft Store -> 'App Installer' uzerinden guncelleyebilirsiniz." -ForegroundColor DarkCyan
        }
    }

    return $result
}

# ============================================================================
# MODUL DISA AKTARIM
# ============================================================================
Export-ModuleMember -Function @(
    'Test-WinGetAvailable',
    'Get-WinGetInfo',
    'Show-WinGetStatus',
    'Show-WinGetNotFoundMessage',
    'ConvertTo-NormalizedWinGetVersion',
    'Get-WinGetLatestRelease',
    'Invoke-WinGetAutoUpdate'
)
