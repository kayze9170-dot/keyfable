param(
    [Parameter(Mandatory = $true)][string]$QtRoot,
    [Parameter(Mandatory = $true)][string]$FfmpegDir,
    [Parameter(Mandatory = $true)][string]$FontsDir,
    [Parameter(Mandatory = $true)][string]$NoticesDir,
    [string]$InnoCompiler = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Program exited with code $LASTEXITCODE"
    }
}

function Assert-X64Exe {
    param([string]$Path)
    $stream = [IO.File]::OpenRead($Path)
    try {
        $reader = [IO.BinaryReader]::new($stream)
        if ($reader.ReadUInt16() -ne 0x5A4D) { throw "Not a Windows executable: $Path" }
        $stream.Position = 0x3C
        $stream.Position = $reader.ReadUInt32()
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Not a Windows x64 executable: $Path"
        }
    } finally {
        $stream.Dispose()
    }
}

function Test-Launch {
    param([string]$Directory, [string]$Screenshot)
    $exe = Join-Path $Directory 'Keyfable.exe'
    Assert-X64Exe $exe
    Invoke-Checked (Join-Path $Directory 'tools/ffmpeg.exe') @('-version')
    $env:OMARCHY_LOOK_SCREENSHOT = $Screenshot
    $process = Start-Process -FilePath $exe -WorkingDirectory $Directory -PassThru
    try {
        if (!$process.WaitForExit(30000)) {
            $process.Kill()
            throw "Keyfable did not exit after the screenshot smoke test: $Directory"
        }
        if ($process.ExitCode -ne 0 -or !(Test-Path -LiteralPath $Screenshot -PathType Leaf) -or
                (Get-Item -LiteralPath $Screenshot).Length -eq 0) {
            throw "Keyfable failed its launch and lesson-library smoke test: $Directory"
        }
    } finally {
        $process.Dispose()
    }
}

function Invoke-Installer {
    param([string]$Exe, [string[]]$Arguments, [string]$Log)
    $process = Start-Process -FilePath $Exe -ArgumentList ($Arguments + "/LOG=`"$Log`"") -Wait -PassThru
    try {
        if ($process.ExitCode -ne 0) {
            if (Test-Path -LiteralPath $Log) { Get-Content -LiteralPath $Log -Tail 40 | Write-Host }
            throw "$Exe exited with code $($process.ExitCode)"
        }
    } finally {
        $process.Dispose()
    }
}

if ($env:OS -ne 'Windows_NT') { throw 'Run this script on Windows.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$InnoCompiler = (Resolve-Path -LiteralPath $InnoCompiler).Path
$versionMatch = Select-String -LiteralPath (Join-Path $root 'src/main.cpp') -Pattern 'setApplicationVersion\("(\d+\.\d+\.\d+)"\)'
if (!$versionMatch) { throw 'Cannot find the application version in src/main.cpp.' }
$version = $versionMatch.Matches[0].Groups[1].Value
$QtRoot = (Resolve-Path $QtRoot).Path
$FfmpegDir = (Resolve-Path $FfmpegDir).Path
$FontsDir = (Resolve-Path $FontsDir).Path
$NoticesDir = (Resolve-Path $NoticesDir).Path
$qtBin = Join-Path $QtRoot 'bin'
$deployQt = Join-Path $qtBin 'windeployqt.exe'
$ffmpeg = Join-Path $FfmpegDir 'ffmpeg.exe'
$ffprobe = Join-Path $FfmpegDir 'ffprobe.exe'
$regular = Join-Path $FontsDir 'LiberationSans-Regular.ttf'
$bold = Join-Path $FontsDir 'LiberationSans-Bold.ttf'
foreach ($path in @($deployQt, $ffmpeg, $ffprobe, $regular, $bold)) {
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing dependency: $path" }
}
if (!(Get-ChildItem -LiteralPath $NoticesDir -Recurse -File | Select-Object -First 1)) {
    throw 'NoticesDir must contain the third-party license and notice files.'
}
Assert-X64Exe $ffmpeg
Assert-X64Exe $ffprobe

$out = Join-Path $root 'build/windows-release'
$build = Join-Path $out 'build'
$work = Join-Path $out ([Guid]::NewGuid().ToString('N'))
$stage = Join-Path $work 'Keyfable'
$testTools = Join-Path $build 'tools'
$savedPath = $env:PATH
$savedBackend = $env:QT_QUICK_BACKEND
$savedPlatform = $env:QT_QPA_PLATFORM
$savedScreenshot = $env:OMARCHY_LOOK_SCREENSHOT
$savedKeys = $env:OMARCHY_LOOK_KEYS
$qtOverrides = @('QT_PLUGIN_PATH', 'QT_QPA_PLATFORM_PLUGIN_PATH', 'QML_IMPORT_PATH', 'QML2_IMPORT_PATH')
$savedQtOverrides = @{}
foreach ($name in $qtOverrides) {
    $savedQtOverrides[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

try {
    New-Item -ItemType Directory -Force -Path $testTools, $stage | Out-Null
    $env:PATH = "$qtBin;$testTools;$FfmpegDir;$savedPath"
    # Run in an x64 Native Tools Command Prompt (MSVC + Ninja).
    Invoke-Checked cmake @('-S', $root, '-B', $build, '-G', 'Ninja',
        '-DCMAKE_BUILD_TYPE=Release', "-DCMAKE_PREFIX_PATH=$QtRoot", '-DCMAKE_CXX_COMPILER=cl')
    Invoke-Checked cmake @('--build', $build, '--parallel')
    $exe = Join-Path $build 'Keyfable.exe'
    Assert-X64Exe $exe
    Copy-Item $ffmpeg, $ffprobe -Destination $testTools -Force
    $env:QT_QUICK_BACKEND = 'software'
    Invoke-Checked ctest @('--test-dir', $build, '--output-on-failure', '--no-tests=error')

    Copy-Item $exe -Destination $stage
    Invoke-Checked $deployQt @('--release', '--qmldir', (Join-Path $root 'src'),
        '--compiler-runtime', (Join-Path $stage 'Keyfable.exe'))
    New-Item -ItemType Directory -Path (Join-Path $stage 'tools'), (Join-Path $stage 'fonts'), (Join-Path $stage 'licenses') | Out-Null
    Copy-Item $ffmpeg -Destination (Join-Path $stage 'tools')
    Copy-Item $regular, $bold -Destination (Join-Path $stage 'fonts')
    Copy-Item (Join-Path $NoticesDir '*') -Destination (Join-Path $stage 'licenses') -Recurse
    foreach ($name in @('LICENSE', 'README.md', 'CHANGELOG.md')) {
        Copy-Item (Join-Path $root $name) -Destination $stage
    }
    if (!(Test-Path (Join-Path $stage 'platforms/qwindows.dll'))) {
        throw 'Missing Qt Windows platform plugin.'
    }

    $candidate = Join-Path $work 'Keyfable-Windows-x64.zip'
    Compress-Archive -Path $stage -DestinationPath $candidate
    $unpacked = Join-Path $work 'unpacked'
    Expand-Archive -LiteralPath $candidate -DestinationPath $unpacked
    $portable = Join-Path $unpacked 'Keyfable'
    $setupName = 'Keyfable-Windows-x64-Setup'
    $setup = Join-Path $work "$setupName.exe"
    Invoke-Checked $InnoCompiler @("/DAppVersion=$version", "/DPackageDir=$stage", "/O$work",
        "/F$setupName", (Join-Path $root 'share/keyfable.iss'))

    # Do not use the development Qt or FFmpeg on PATH during the portable check.
    $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
    foreach ($name in $qtOverrides) {
        [Environment]::SetEnvironmentVariable($name, $null, 'Process')
    }
    $env:QT_QPA_PLATFORM = 'windows'
    $env:OMARCHY_LOOK_KEYS = 'F3'
    Test-Launch $portable (Join-Path $work 'portable-smoke.png')

    $installed = Join-Path $work 'Installed Keyfable'
    $shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Keyfable.lnk'
    $uninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\io.github.kayze9170-dot.keyfable_is1'
    if ((Test-Path -LiteralPath $uninstallKey) -or (Test-Path -LiteralPath $shortcut)) {
        throw 'Use a clean Windows account for the installer smoke test; Keyfable is already registered.'
    }
    $silent = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART')
    $uninstaller = Join-Path $installed 'unins000.exe'
    try {
        Invoke-Installer $setup ($silent + @('/SP-', "/DIR=`"$installed`"")) (Join-Path $work 'install.log')
        if (!(Test-Path -LiteralPath $shortcut -PathType Leaf) -or !(Test-Path -LiteralPath $uninstaller -PathType Leaf) -or
                (Get-ItemPropertyValue -LiteralPath $uninstallKey -Name DisplayVersion) -ne $version) {
            throw 'Keyfable installation did not register its shortcut, uninstaller and version.'
        }
        Test-Launch $installed (Join-Path $work 'installed-smoke.png')
    } finally {
        if (Test-Path -LiteralPath $uninstaller -PathType Leaf) {
            Invoke-Installer $uninstaller $silent (Join-Path $work 'uninstall.log')
        }
    }
    foreach ($path in @((Join-Path $installed 'Keyfable.exe'), $shortcut, $uninstallKey)) {
        if (Test-Path -LiteralPath $path) { throw "Uninstall left behind: $path" }
    }

    $zip = Join-Path $out 'Keyfable-Windows-x64.zip'
    Copy-Item $candidate -Destination $zip -Force
    $publishedSetup = Join-Path $out "$setupName.exe"
    Copy-Item $setup -Destination $publishedSetup -Force
    Get-FileHash -LiteralPath $zip, $publishedSetup -Algorithm SHA256 | ForEach-Object {
        "$($_.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($_.Path))"
    } | Set-Content -Encoding ascii (Join-Path $out 'SHA256SUMS')
    Write-Host "Verified archive and installer: $zip, $publishedSetup"
    Write-Host "Installer smoke test logs and screenshots: $work"
} finally {
    $env:PATH = $savedPath
    $env:QT_QUICK_BACKEND = $savedBackend
    $env:QT_QPA_PLATFORM = $savedPlatform
    $env:OMARCHY_LOOK_SCREENSHOT = $savedScreenshot
    $env:OMARCHY_LOOK_KEYS = $savedKeys
    foreach ($name in $qtOverrides) {
        [Environment]::SetEnvironmentVariable($name, $savedQtOverrides[$name], 'Process')
    }
}
