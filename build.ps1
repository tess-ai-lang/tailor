# Tailor CLI executable build script (tessc 0.6.20+)
#
# Usage (Windows PowerShell 5.1 / PowerShell 7+; other platforms may use pwsh):
#   powershell -File build.ps1 [-OutputDir dist] [-Platform win|posix]
#
# Compiles src/main.tess in static plugin mode using the root tess.toml manifest
# and the prebuilt plugin .tlb files under libs/, producing
# <OutputDir>/tailor[.exe].
# Validates that every [plugins.*] tlb referenced by tess.toml exists and that
# its target matches the requested platform. Prints the command text of each
# step before executing it. Any failure aborts the build.
# On Windows, copies the OpenSSL 3 runtime DLLs (libssl-3-x64.dll,
# libcrypto-3-x64.dll) and a CA certificate bundle (cert.pem) next to the built
# executable, because tess.http 0.2.1 implements HTTPS through OpenSSL 3.

param(
    [string]$OutputDir = "dist",
    [ValidateSet("win", "posix")]
    [string]$Platform = $(if ($env:OS -eq "Windows_NT") { "win" } else { "posix" })
)

function Show-Step([string]$Command) {
    Write-Host "> $Command"
}

function Find-RuntimeFile([string]$FileName, [string[]]$SearchDirs) {
    foreach ($Dir in $SearchDirs) {
        if ([string]::IsNullOrEmpty($Dir)) {
            continue
        }
        $Candidate = Join-Path $Dir $FileName
        if (Test-Path $Candidate -PathType Leaf) {
            return (Resolve-Path $Candidate).Path
        }
    }
    return $null
}

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path $PSScriptRoot).Path
if (-not [System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $RepoRoot $OutputDir
}

Show-Step "Get-Command tessc -ErrorAction SilentlyContinue"
if ($null -eq (Get-Command tessc -ErrorAction SilentlyContinue)) {
    throw "tessc not found in PATH"
}

$Manifest = Join-Path $RepoRoot "tess.toml"
Show-Step "Test-Path `"$Manifest`""
if (-not (Test-Path $Manifest)) {
    throw "manifest not found: $Manifest"
}
Show-Step "Get-Content -Raw -Encoding UTF8 `"$Manifest`""
$ManifestText = Get-Content -Raw -Encoding UTF8 $Manifest
if ($ManifestText -notmatch '(?ms)^\s*\[package\].*?^\s*name\s*=\s*"([^"]+)"') {
    throw "package name not found in [package] section of $Manifest"
}
$PackageName = $Matches[1]
if ($ManifestText -notmatch '(?ms)^\s*\[package\].*?^\s*version\s*=\s*"([^"]+)"') {
    throw "package version not found in [package] section of $Manifest"
}
$Version = $Matches[1]

$TlbMatches = [regex]::Matches($ManifestText, '(?m)^\s*tlb\s*=\s*"([^"]+)"\s*$')
if ($TlbMatches.Count -eq 0) {
    throw "no [plugins.*] tlb entries found in $Manifest"
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($Match in $TlbMatches) {
    $TlbRel = $Match.Groups[1].Value
    $TlbPath = Join-Path $RepoRoot $TlbRel
    Show-Step "Test-Path `"$TlbPath`""
    if (-not (Test-Path $TlbPath)) {
        throw "plugin tlb not found: $TlbPath"
    }
    Show-Step "[System.IO.Compression.ZipFile]::OpenRead(`"$TlbPath`") # read tlb.json target"
    $Zip = [System.IO.Compression.ZipFile]::OpenRead($TlbPath)
    try {
        $MetaEntry = $Zip.GetEntry("tlb.json")
        if ($null -eq $MetaEntry) {
            throw "plugin tlb has no tlb.json: $TlbPath"
        }
        $MetaReader = New-Object System.IO.StreamReader($MetaEntry.Open())
        try {
            $Meta = $MetaReader.ReadToEnd() | ConvertFrom-Json
        } finally {
            $MetaReader.Close()
        }
        $Target = [string]$Meta.target
        if ($Platform -eq "win" -and $Target -notmatch "windows") {
            throw "plugin tlb '$TlbRel' target '$Target' does not match platform 'win'"
        }
        if ($Platform -eq "posix" -and $Target -notmatch "linux") {
            throw "plugin tlb '$TlbRel' target '$Target' does not match platform 'posix' (rebuild POSIX-target tlbs from sibling repos first)"
        }
    } finally {
        $Zip.Dispose()
    }
}

$Source = Join-Path $RepoRoot "src/main.tess"
Show-Step "Test-Path `"$Source`""
if (-not (Test-Path $Source)) {
    throw "entry source not found: $Source"
}

$ExeName = if ($Platform -eq "win") { "$PackageName.exe" } else { $PackageName }
$Exe = Join-Path $OutputDir $ExeName
Show-Step "New-Item -ItemType Directory -Path `"$OutputDir`" -Force"
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
if (Test-Path $Exe) {
    Show-Step "Remove-Item -Force `"$Exe`""
    Remove-Item -Force $Exe
}

Show-Step "Push-Location `"$RepoRoot`""
Push-Location $RepoRoot
try {
    Show-Step "tessc build --plugin-mode=static -o `"$Exe`" `"src/main.tess`""
    & tessc build --plugin-mode=static -o $Exe "src/main.tess"
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Exe)) {
        throw "tessc build failed"
    }
} finally {
    Show-Step "Pop-Location"
    Pop-Location
}

if ($Platform -eq "win") {
    $OpenSslSearchDirs = New-Object System.Collections.ArrayList
    [void]$OpenSslSearchDirs.Add($OutputDir)
    [void]$OpenSslSearchDirs.Add($RepoRoot)
    foreach ($Dir in ($env:PATH -split ";")) {
        [void]$OpenSslSearchDirs.Add($Dir.Trim())
    }
    [void]$OpenSslSearchDirs.Add("C:\Program Files\Git\mingw64\bin")
    [void]$OpenSslSearchDirs.Add("C:\Program Files\Git\usr\bin")
    if (-not [string]::IsNullOrEmpty($env:ProgramFiles)) {
        [void]$OpenSslSearchDirs.Add((Join-Path $env:ProgramFiles "OpenSSL-Win64\bin"))
    }
    [void]$OpenSslSearchDirs.Add("C:\OpenSSL-Win64\bin")

    $OpenSslBinDir = $null
    foreach ($RuntimeFile in @("libssl-3-x64.dll", "libcrypto-3-x64.dll")) {
        $Target = Join-Path $OutputDir $RuntimeFile
        if (Test-Path $Target -PathType Leaf) {
            $Source = (Resolve-Path $Target).Path
        } else {
            $Source = Find-RuntimeFile $RuntimeFile ([string[]]$OpenSslSearchDirs)
        }
        if ($null -eq $Source) {
            throw "OpenSSL 3 runtime DLL not found: $RuntimeFile (install OpenSSL 3 or add its bin directory to PATH)"
        }
        if ($null -eq $OpenSslBinDir) {
            $OpenSslBinDir = Split-Path -Parent $Source
        }
        if ($Source -ne $Target) {
            Show-Step "Copy-Item -Force `"$Source`" `"$Target`""
            Copy-Item -Force $Source $Target
        }
    }

    $CertTarget = Join-Path $OutputDir "cert.pem"
    $CertSource = $null
    if (Test-Path $CertTarget -PathType Leaf) {
        $CertSource = (Resolve-Path $CertTarget).Path
    }
    if ($null -eq $CertSource -and -not [string]::IsNullOrEmpty($env:SSL_CERT_FILE)) {
        $CertCandidate = $env:SSL_CERT_FILE.Trim()
        if (Test-Path $CertCandidate -PathType Leaf) {
            $CertSource = (Resolve-Path $CertCandidate).Path
        }
    }
    if ($null -eq $CertSource) {
        $CertRelPaths = @(
            "..\etc\ssl\cert.pem",
            "..\etc\ssl\certs\ca-bundle.crt",
            "..\ssl\certs\ca-bundle.crt",
            "..\ssl\cert.pem",
            "cert.pem"
        )
        $CertSearchDirs = New-Object System.Collections.ArrayList
        foreach ($RelPath in $CertRelPaths) {
            [void]$CertSearchDirs.Add((Join-Path $OpenSslBinDir $RelPath))
        }
        if (-not [string]::IsNullOrEmpty($env:ProgramFiles)) {
            $GitSsl = Join-Path $env:ProgramFiles "Git\mingw64\etc\ssl"
            [void]$CertSearchDirs.Add((Join-Path $GitSsl "cert.pem"))
            [void]$CertSearchDirs.Add((Join-Path $GitSsl "certs\ca-bundle.crt"))
        }
        [void]$CertSearchDirs.Add("C:\Program Files\Git\mingw64\etc\ssl\cert.pem")
        [void]$CertSearchDirs.Add("C:\Program Files\Git\mingw64\etc\ssl\certs\ca-bundle.crt")
        foreach ($CertCandidate in $CertSearchDirs) {
            if (Test-Path $CertCandidate -PathType Leaf) {
                $CertSource = (Resolve-Path $CertCandidate).Path
                break
            }
        }
    }
    if ($null -eq $CertSource) {
        throw "OpenSSL CA certificate bundle not found (set SSL_CERT_FILE or install Git for Windows / OpenSSL CA certs)"
    }
    if ($CertSource -ne $CertTarget) {
        Show-Step "Copy-Item -Force `"$CertSource`" `"$CertTarget`""
        Copy-Item -Force $CertSource $CertTarget
    }
}

Write-Host "Tailor CLI executable built"
Write-Host "  package  : $PackageName"
Write-Host "  version  : $Version"
Write-Host "  platform : $Platform"
Write-Host "  exe      : $Exe"
Write-Host "  size     : $((Get-Item $Exe).Length) bytes"
