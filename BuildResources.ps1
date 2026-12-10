
# ============================================================
# TOOL PATHS
# Change these paths if Lazarus is installed elsewhere.
# ============================================================

# Free Pascal resource compiler
$FpcResPath = 'C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpcres.exe'

# Lazarus build tool
$LazBuildPath = 'C:\lazarus\lazbuild.exe'


# ============================================================
# REQUIRE POWERSHELL 7 OR LATER
# ============================================================

if ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Host ''
    Write-Host 'ERROR: PowerShell 7 or later is required.' -ForegroundColor Red
    Write-Host "Your current PowerShell version: $($PSVersionTable.PSVersion)"
    Write-Host ''
    Write-Host 'Download the latest portable PowerShell 7 release:'
    Write-Host 'https://github.com/PowerShell/PowerShell/releases/latest' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'Download: PowerShell-<version>-win-x64.zip'
    Write-Host 'Extract the archive and run this script using pwsh.exe.'
    Write-Host 'No installation is required.'
    Write-Host ''
    exit 1
}

$ErrorActionPreference = 'Stop'


# ============================================================
# PROJECT PATHS
# ============================================================

$ProjectDir = $PSScriptRoot

$ResourcesDir = Join-Path $ProjectDir 'resources'
$LicensesDir = Join-Path $ProjectDir 'LICENSES'
$OutputDir = Join-Path $ProjectDir 'build\embedded-resources'

$VersionRcFile = Join-Path $ProjectDir 'RidbowtTrayFlagVersion.rc'
$VersionResFile = Join-Path $ProjectDir 'RidbowtTrayFlagVersion.res'

$RcFile = Join-Path $OutputDir 'RidbowtTrayFlagResources.rc'
$ResFile = Join-Path $OutputDir 'RidbowtTrayFlagResources.res'
$IndexFile = Join-Path $OutputDir 'resource_index.txt'

$ProjectFile = Join-Path $ProjectDir 'RidbowtTrayFlag.lpi'
$ExeFile = Join-Path $ProjectDir 'RidbowtTrayFlag.exe'


# ============================================================
# RESOURCE NAME GENERATION
# ============================================================

function Get-EmbeddedResourceName {
    param([string]$ResourcePath)

    $NormalizedPath = $ResourcePath.Replace('/', '\').ToUpperInvariant()
    $Bytes = [System.Text.Encoding]::UTF8.GetBytes($NormalizedPath)

    $Name = 'R_'

    foreach ($Byte in $Bytes) {
        if (($Byte -ge 65 -and $Byte -le 90) -or
            ($Byte -ge 48 -and $Byte -le 57)) {
            $Name += [char]$Byte
        }
        else {
            $Name += '_' + $Byte.ToString('X2') + '_'
        }
    }

    return $Name
}


# ============================================================
# BUILD
# ============================================================

$OriginalLocation = Get-Location

try {
    Set-Location $ProjectDir

    Write-Host ''
    Write-Host '============================================================'
    Write-Host ' RIDBOWT TRAY FLAG - BUILD'
    Write-Host '============================================================'
    Write-Host ''

    # --------------------------------------------------------
    # Check required files and tools
    # --------------------------------------------------------

    if (-not (Test-Path $FpcResPath -PathType Leaf)) {
        throw "fpcres.exe not found: $FpcResPath"
    }

    if (-not (Test-Path $LazBuildPath -PathType Leaf)) {
        throw "lazbuild.exe not found: $LazBuildPath"
    }

    if (-not (Test-Path $ResourcesDir -PathType Container)) {
        throw "Resources directory not found: $ResourcesDir"
    }

    if (-not (Test-Path $LicensesDir -PathType Container)) {
        throw "Licenses directory not found: $LicensesDir"
    }

    if (-not (Test-Path $VersionRcFile -PathType Leaf)) {
        throw "Version resource source not found: $VersionRcFile"
    }

    if (-not (Test-Path $ProjectFile -PathType Leaf)) {
        throw "Lazarus project file not found: $ProjectFile"
    }


    # --------------------------------------------------------
    # 1. Compile application version information
    # --------------------------------------------------------

    Write-Host '[1/3] Compiling version information...' -ForegroundColor Cyan

    & $FpcResPath -of res $VersionRcFile -o $VersionResFile

    if ($LASTEXITCODE -ne 0) {
        throw "Version resource compilation failed with exit code $LASTEXITCODE"
    }

    if (-not (Test-Path $VersionResFile -PathType Leaf)) {
        throw "Version resource was not created: $VersionResFile"
    }

    Write-Host 'Version resource compiled successfully.' -ForegroundColor Green
    Write-Host "Output: $VersionResFile"
    Write-Host ''


    # --------------------------------------------------------
    # 2. Generate and compile embedded application resources
    # --------------------------------------------------------

    Write-Host '[2/3] Building embedded resources...' -ForegroundColor Cyan

    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

    $Files = @()

    $Files += Get-ChildItem -Path $ResourcesDir -File -Recurse |
        Where-Object {
            $_.Extension -notin @('.rc', '.res')
        } |
        ForEach-Object {
            [PSCustomObject]@{
                FullPath = $_.FullName
                RelativePath = [System.IO.Path]::GetRelativePath(
                    $ResourcesDir,
                    $_.FullName
                ).Replace('/', '\')
            }
        }

    $LicenseFiles = @(
        'Inter\OFL.txt'
        'Twemoji\LICENSE.txt'
    )

    foreach ($LicenseRelativePath in $LicenseFiles) {
        $LicenseFullPath = Join-Path $LicensesDir $LicenseRelativePath

        if (-not (Test-Path $LicenseFullPath -PathType Leaf)) {
            throw "Required license file not found: $LicenseFullPath"
        }

        $Files += [PSCustomObject]@{
            FullPath = $LicenseFullPath
            RelativePath = 'LICENSES\' + $LicenseRelativePath
        }
    }

    $Files = @($Files | Sort-Object RelativePath)

    $Names = @{}

    foreach ($File in $Files) {
        $ResourceName = Get-EmbeddedResourceName $File.RelativePath

        if ($Names.ContainsKey($ResourceName)) {
            throw "Duplicate resource name: $ResourceName"
        }

        $Names[$ResourceName] = $File.RelativePath
    }

    $IndexLines = @($Files | ForEach-Object { $_.RelativePath })

    $Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

    [System.IO.File]::WriteAllLines($IndexFile, $IndexLines, $Utf8NoBom)

    $IndexResourceName = Get-EmbeddedResourceName 'resource_index.txt'

    if ($Names.ContainsKey($IndexResourceName)) {
        throw "Resource name collision with resource_index.txt"
    }

    $RcLines = [System.Collections.Generic.List[string]]::new()

    foreach ($File in $Files) {
        $ResourceName = Get-EmbeddedResourceName $File.RelativePath
        $FullPath = $File.FullPath.Replace('\', '/')

        $RcLines.Add("$ResourceName RCDATA `"$FullPath`"")
    }

    $IndexFullPath = $IndexFile.Replace('\', '/')
    $RcLines.Add("$IndexResourceName RCDATA `"$IndexFullPath`"")

    [System.IO.File]::WriteAllLines($RcFile, $RcLines, $Utf8NoBom)

    Write-Host "Resources found: $($Files.Count)"
    Write-Host "Resource index: $IndexFile"
    Write-Host "RC file: $RcFile"

    & $FpcResPath -of res $RcFile -o $ResFile

    if ($LASTEXITCODE -ne 0) {
        throw "Embedded resource compilation failed with exit code $LASTEXITCODE"
    }

    if (-not (Test-Path $ResFile -PathType Leaf)) {
        throw "Embedded resource file was not created: $ResFile"
    }

    Write-Host 'Embedded resources compiled successfully.' -ForegroundColor Green
    Write-Host "Output: $ResFile"
    Write-Host "Size: $((Get-Item $ResFile).Length) bytes"
    Write-Host ''


    # --------------------------------------------------------
    # 3. Build application
    # --------------------------------------------------------

    Write-Host '[3/3] Compiling Ridbowt Tray Flag...' -ForegroundColor Cyan

    & $LazBuildPath --build-all --opt="-g-" --opt="-Xs" '.\RidbowtTrayFlag.lpi'

    if ($LASTEXITCODE -ne 0) {
        throw "Lazarus compilation failed with exit code $LASTEXITCODE"
    }

    if (-not (Test-Path $ExeFile -PathType Leaf)) {
        throw "Application EXE was not created: $ExeFile"
    }

    Write-Host ''
    Write-Host '============================================================'
    Write-Host ' BUILD COMPLETED SUCCESSFULLY!'
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host ''
    Write-Host "Executable: $ExeFile"
    Write-Host "Size: $((Get-Item $ExeFile).Length) bytes"
    Write-Host ''
}
catch {
    Write-Host ''
    Write-Host '============================================================'
    Write-Host ' BUILD FAILED!'
    Write-Host '============================================================' -ForegroundColor Red
    Write-Host ''
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Host ''
    exit 1
}
finally {
    Set-Location $OriginalLocation
}
