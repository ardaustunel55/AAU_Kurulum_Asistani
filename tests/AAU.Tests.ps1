# ============================================================================
# AAU KURULUM ASISTANI - PESTER TEST SUITE (Pester 3.4+ uyumlu)
# ============================================================================
$script:RepoRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $script:RepoRoot "modules\installer\catalog_manager.psm1") -Force -Global
Import-Module (Join-Path $script:RepoRoot "modules\installer\winget_installer.psm1") -Force -Global

Describe "AAU Katalog Sema Dogrulamasi" {
    It "apps.json gecerli olmali ve sema hatasi icermemeli" {
        $cat = Import-AppCatalog -CatalogPath (Join-Path $script:RepoRoot "data\apps\apps.json") -ForceRefresh
        $cat | Should Not BeNullOrEmpty
        $res = Test-CatalogSchema -Catalog $cat
        $res.IsValid | Should Be $true
        $res.Errors.Count | Should Be 0
        $res.Warnings.Count | Should Be 0
    }

    It "Tekrarlanan uygulama ID ve HTTP URL reddedilmeli" {
        $bad = [PSCustomObject]@{
            version      = "1.0.0"
            categories   = @([PSCustomObject]@{ id = "cat1"; name = "Cat 1" })
            applications = @(
                [PSCustomObject]@{ Id = "Same.Id"; Name = "A"; Category = "cat1"; Source = "winget"; Publisher = "P"; Description = "D"; Website = "https://example.com" },
                [PSCustomObject]@{ Id = "Same.Id"; Name = "B"; Category = "missing"; Source = "direct_url"; InstallType = "direct_url"; DownloadUrl = "http://example.com/setup.exe"; Publisher = "P"; Description = "D"; Website = "https://example.com" }
            )
        }
        $res = Test-CatalogSchema -Catalog $bad
        $res.IsValid | Should Be $false
        (@($res.Errors -match 'Tekrarlanan').Count -gt 0) | Should Be $true
        (@($res.Errors -match 'Tanimsiz kategori').Count -gt 0) | Should Be $true
        (@($res.Errors -match 'HTTPS').Count -gt 0) | Should Be $true
    }
}

Describe "AAU Guvenlik ve Kaynak Politikalari" {
    It "direct_url politikasi Restricted ve hash/imza zorunlu olmali" {
        $p = Get-InstallSourcePolicy -Source "direct_url"
        $p.TrustLevel | Should Be "Restricted"
        $p.RequiresHashOrSig | Should Be $true
    }

    It "Invoke-DirectUrlInstall HTTP baglantisini reddetmeli" {
        $app = [PSCustomObject]@{
            Id          = "Test.Insecure"
            Name        = "Insecure"
            Source      = "direct_url"
            InstallType = "direct_url"
            DownloadUrl = "http://example.com/test.exe"
        }
        $r = Invoke-DirectUrlInstall -App $app -IsBulkMode
        $r.Success | Should Be $false
        $r.Verified | Should Be $false
    }

    It "Test-DownloadedFileSecurity SHA-256 uyusmazligini reddetmeli" {
        $tmp = Join-Path $env:TEMP ("aau_pester_" + [guid]::NewGuid().ToString("N") + ".ps1")
        try {
            [System.IO.File]::WriteAllText($tmp, "Write-Output 'ok'")
            $r = Test-DownloadedFileSecurity -FilePath $tmp -ExpectedSha256 ("0" * 64)
            $r.IsValid | Should Be $false
        } finally {
            if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        }
    }
}

Describe "AAU Yedekleme ve Geri Yukleme" {
    It "Katalog yedekleme ve geri yukleme hash butunlugunu korumali" {
        $dir = Join-Path $env:TEMP ("aau_pester_bak_" + [guid]::NewGuid().ToString("N"))
        try {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            $orig = Join-Path $script:RepoRoot "data\apps\apps.json"
            $work = Join-Path $dir "apps.json"
            $bak  = Join-Path $dir "apps.bak.json"
            Copy-Item -LiteralPath $orig -Destination $work -Force
            $h1 = (Get-FileHash -LiteralPath $work -Algorithm SHA256).Hash
            Copy-Item -LiteralPath $work -Destination $bak -Force
            [System.IO.File]::WriteAllText($work, "{invalid")
            Copy-Item -LiteralPath $bak -Destination $work -Force
            $h2 = (Get-FileHash -LiteralPath $work -Algorithm SHA256).Hash
            $h2 | Should Be $h1
        } finally {
            if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
}
