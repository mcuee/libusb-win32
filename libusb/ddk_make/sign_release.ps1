# oooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooo
# LIBUSB-WIN32 RELEASE SIGNING
#
# Signs a release that was built by GitHub Actions. Nothing is compiled.
# Called by sign_release.bat:
#
#   sign_release.bat 1.5.3              downloads release 1.5.3 from GitHub
#   sign_release.bat C:\dir\file.zip    uses a downloaded unsigned package
#
#   - Signs the programs, libraries and drivers
#   - Submits the drivers to Microsoft [see submit.bat] and uses the result
#   - Makes the zip files and the installer again, and signs the installer
#
# The signed packages are placed in packages\signed\<version>
#
# If the submission is done by hand, or its result was downloaded later, add
#   -SignedZip <signed archive from Microsoft>
# oooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooo
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string] $Release,

    [Parameter(Mandatory = $true)]
    [string] $CertFile,

    [string] $SignedZip,

    [string] $Repository = 'mcuee/libusb-win32'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$timestampUrl = 'http://timestamp.globalsign.com/tsa/r6advanced1'

function Get-MakeConfig([string] $Name) {
    $line = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'make.cfg') | Where-Object { $_ -match "^$Name=" } | Select-Object -First 1
    return ($line -replace '^[^=]*=', '')
}

function Invoke-Checked([string] $File, [string[]] $Arguments) {
    & $File @Arguments | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path -Leaf $File) failed with exit code $LASTEXITCODE" }
}

function Find-SignTool {
    $command = Get-Command signtool.exe -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    # An installed SDK, or the EWDK
    foreach ($root in "${env:ProgramFiles(x86)}\Windows Kits\10\bin", (Join-Path (Get-MakeConfig WINDDK_BASE) 'Program Files\Windows Kits\10\bin' -ErrorAction SilentlyContinue)) {
        if (-not $root) { continue }
        $tool = Get-ChildItem -Path "$root\10.*\x64\signtool.exe" -ErrorAction SilentlyContinue |
            Sort-Object { [version] $_.Directory.Parent.Name } | Select-Object -Last 1
        if ($tool) { return $tool.FullName }
    }
    throw 'signtool.exe not found. Install the Windows SDK, or mount the EWDK.'
}

function Add-Signature([string[]] $Files) {
    Invoke-Checked $signTool (@('sign', '/f', $CertFile, '/as', '/v', '/fd', 'sha256', '/tr', $timestampUrl, '/td', 'sha256') + $Files)
}

# Check everything that is needed, before anything is signed
$signTool = Find-SignTool
$zipTool = Get-MakeConfig ZIP
$iscc = Get-MakeConfig ISCC
foreach ($file in $zipTool, $iscc, $CertFile) {
    if (-not (Test-Path -LiteralPath $file)) { throw "$file not found [see make.cfg]" }
}
$CertFile = (Resolve-Path -LiteralPath $CertFile).ProviderPath
if ($SignedZip) { $SignedZip = (Resolve-Path -LiteralPath $SignedZip).ProviderPath }

# Get the unsigned package
$packages = Join-Path $PSScriptRoot 'packages'
if ($Release -match '^\d+\.\d+\.\d+(\.\d+)?$') {
    $version = $Release
    if (-not $Matches[1]) { $version += '.0' }
    [void] (New-Item -ItemType Directory -Force -Path $packages)
    $zip = Join-Path $packages "libusb-win32-unsigned-$version.zip"
    $url = "https://github.com/$Repository/releases/download/release_$version/libusb-win32-unsigned-$version.zip"
    Write-Host "[Sign] downloading $url"
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
} else {
    $zip = (Resolve-Path -LiteralPath $Release).ProviderPath
    if ((Split-Path -Leaf $zip) -notmatch '^libusb-win32-unsigned-(\d+\.\d+\.\d+\.\d+)\.zip$') {
        throw "$zip is not a libusb-win32-unsigned-<version>.zip"
    }
    $version = $Matches[1]
}
Write-Host "[Sign] $zip"
Write-Host "[Sign] SHA256 $((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash) [compare with the release page]"

$work = Join-Path $packages "signing\$version"
$output = Join-Path $packages "signed\$version"
$content = Join-Path $work 'content'
$signedDir = Join-Path $work 'microsoft'
# The other files are kept, as the signed archive from Microsoft may be one of them
foreach ($dir in $content, $signedDir, $output) {
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
    [void] (New-Item -ItemType Directory -Force -Path $dir)
}
Expand-Archive -LiteralPath $zip -DestinationPath $content

$binNames = @{ Debug = "libusb-win32-bin-debug-$version"; Release = "libusb-win32-bin-$version" }
$setupDir = Join-Path $content 'libusb-win32-devel-filter'
$inf = @(Get-ChildItem -Path (Join-Path $content "$($binNames.Release)\bin\*.inf"))
if ($inf.Count -ne 1) { throw "No driver INF file found in $zip" }
$driver = $inf[0].BaseName

# The files of the driver package
$driverFiles = @("$driver.inf", "$driver.cat", "x86\${driver}_x86.dll")
foreach ($arch in 'amd64', 'arm64') { $driverFiles += "$arch\$driver.sys", "$arch\$driver.dll" }
foreach ($config in 'Debug', 'Release') {
    foreach ($file in $driverFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $content "$($binNames[$config])\bin\$file"))) { throw "$zip has no $config $file" }
    }
}

# Sign all binaries
$binaries = foreach ($config in 'Debug', 'Release') {
    Get-ChildItem -Path (Join-Path $content "$($binNames[$config])\bin") -Recurse -Include *.sys, *.dll, *.exe | ForEach-Object { $_.FullName }
}
Add-Signature $binaries

# Submit the drivers to Microsoft
if (-not $SignedZip) {
    $cab = Join-Path $work "$driver.cab"
    $ddf = @(
        '.OPTION EXPLICIT', '.Set CabinetFileCountThreshold=0', '.Set FolderFileCountThreshold=0',
        '.Set FolderSizeThreshold=0', '.Set MaxCabinetSize=0', '.Set MaxDiskFileCount=0', '.Set MaxDiskSize=0',
        '.Set CompressionType=MSZIP', '.Set Cabinet=on', '.Set Compress=on',
        ".Set CabinetNameTemplate=$driver.cab", ".Set DiskDirectoryTemplate=`"$work`"",
        ".Set RptFileName=`"$work\setup.rpt`"", ".Set InfFileName=`"$work\setup.inf`""
    )
    # Every driver package must be in a separate folder of the CAB
    foreach ($config in 'Debug', 'Release') {
        foreach ($file in $driverFiles) {
            $ddf += ".Set DestinationDir=$((Join-Path $config (Split-Path -Parent $file)).TrimEnd('\'))"
            $ddf += "`"$(Join-Path $content "$($binNames[$config])\bin\$file")`""
        }
    }
    $ddfFile = Join-Path $work "$driver.ddf"
    $ddf | Set-Content -LiteralPath $ddfFile -Encoding Default
    Invoke-Checked "$env:SystemRoot\System32\makecab.exe" @('/f', $ddfFile)
    Add-Signature $cab

    & (Join-Path $PSScriptRoot 'submit.bat') $cab $driver | Out-Host
    if ($LASTEXITCODE -eq 3) {
        Write-Host "[Sign] Submit this file to Microsoft: $cab"
        Write-Host "[Sign] Then run: sign_release.bat `"$zip`" -SignedZip <signed archive from Microsoft>"
        exit 3
    }
    if ($LASTEXITCODE -ne 0) { throw 'The submission to Microsoft failed' }
    $SignedZip = Join-Path $work "$driver-signed.zip"
}

# Replace the driver packages with the signed ones. Microsoft returns every
# folder of the CAB below 'drivers' in the archive. Nothing is replaced unless
# all files are present.
Expand-Archive -LiteralPath $SignedZip -DestinationPath $signedDir
$signedDir = Join-Path $signedDir 'drivers'
$missing = foreach ($config in 'Debug', 'Release') {
    $driverFiles | ForEach-Object { "$config\$_" } | Where-Object { -not (Test-Path -LiteralPath (Join-Path $signedDir $_)) }
}
if ($missing) { throw "$SignedZip is missing: $($missing -join ', ')" }
foreach ($config in 'Debug', 'Release') {
    # The INF has the version. A signed archive of another release must not be used
    $target = Join-Path $content "$($binNames[$config])\bin"
    $driverVer = foreach ($dir in "$signedDir\$config", $target) { (Select-String -LiteralPath "$dir\$driver.inf" -Pattern "^\s*DriverVer").Line.Trim() }
    if (-not $driverVer[0] -or $driverVer[0] -ne $driverVer[1]) {
        throw "$SignedZip does not belong to release $version"
    }
    foreach ($file in $driverFiles) {
        Copy-Item -LiteralPath (Join-Path $signedDir "$config\$file") -Destination (Join-Path $target $file) -Force
    }
}

# Make the packages
Push-Location $content
try {
    foreach ($name in $binNames.Values) {
        Invoke-Checked $zipTool @('a', '-tzip', '-r', (Join-Path $output "$name.zip"), ".\$name")
    }
} finally {
    Pop-Location
}
Invoke-Checked $iscc @("/O$output", (Join-Path $setupDir 'filter-bin-setup.iss'))
$setup = Join-Path $output "libusb-win32-devel-filter-$version.exe"
Add-Signature $setup

Write-Host ''
Write-Host "[Sign] Release $version is signed. The packages are in $output"
Write-Host "[Sign] To publish it, edit https://github.com/$Repository/releases/tag/release_$version"
Write-Host '[Sign]   - add these files, and remove the unsigned package'
Write-Host '[Sign]   - clear "Set as a pre-release"'
