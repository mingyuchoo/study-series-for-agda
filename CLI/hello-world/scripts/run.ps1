<#
.SYNOPSIS
    의존성 설치 → 포맷팅 → 린팅 → 빌드 → 테스트 → 실행을 순서대로 수행합니다.
.DESCRIPTION
    한 단계라도 실패하면 즉시 중단합니다. (Linux/macOS에서는 scripts/run.sh 사용)
    Windows PowerShell 5.1이 한글을 올바르게 읽도록 이 파일은 UTF-8 BOM으로 저장합니다.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\run.ps1
#>
$ErrorActionPreference = 'Stop'

$AgdaSeries = '2.8'
$AgdaVersion = '2.8.0.2'
$GhcVersion = '9.10.3'
$StdlibVersion = '2.4'
$FixWhitespaceVersion = '0.1'
$ExpectedOutput = 'Hello, World!'

$Root = Split-Path -Parent $PSScriptRoot
$OnWindows = $env:OS -eq 'Windows_NT'
$Sep = [IO.Path]::PathSeparator

if ($OnWindows) {
    $prefix = if ($env:GHCUP_INSTALL_BASE_PREFIX) { $env:GHCUP_INSTALL_BASE_PREFIX } else { 'C:\' }
    $GhcupBin = Join-Path $prefix 'ghcup\bin'
    $CabalDir = if ($env:CABAL_DIR) { $env:CABAL_DIR } else { Join-Path $prefix 'cabal' }
    $DataDir = $env:LOCALAPPDATA
} else {
    $prefix = if ($env:GHCUP_INSTALL_BASE_PREFIX) { $env:GHCUP_INSTALL_BASE_PREFIX } else { $HOME }
    $GhcupBin = Join-Path $prefix '.ghcup/bin'
    $CabalDir = if ($env:CABAL_DIR) { $env:CABAL_DIR } else { Join-Path $HOME '.cabal' }
    $DataDir = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { Join-Path $HOME '.local/share' }
}
$CabalBin = Join-Path $CabalDir 'bin'
$StdlibDir = Join-Path (Join-Path $DataDir 'agda') "agda-stdlib-$StdlibVersion"
$Temp = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
$script:Agda = 'agda'

function Write-Step([string]$Message) { Write-Host "`n==> $Message" }

function Test-Tool([string]$Name) {
    [bool](Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue)
}

# 외부 명령은 실패해도 예외를 던지지 않으므로 종료 코드를 직접 확인합니다.
function Invoke-Tool([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command 실패 (종료 코드 $LASTEXITCODE)" }
}

# 출력 없이 실행하고 성공 여부만 돌려줍니다.
function Test-Command([string]$Command, [string[]]$Arguments) {
    # PowerShell 5.1은 리디렉션한 stderr를 오류로 취급하므로 잠시 완화합니다.
    $ErrorActionPreference = 'Continue'
    & $Command @Arguments *> $null
    $LASTEXITCODE -eq 0
}

function Install-Ghcup {
    if (Test-Tool 'ghcup') { return }
    if (-not $OnWindows) { throw 'ghcup이 없습니다. Linux/macOS에서는 scripts/run.sh를 사용하세요.' }
    Write-Host 'ghcup 설치 중...'
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $installer = Join-Path $Temp 'bootstrap-haskell.ps1'
    Invoke-WebRequest 'https://www.haskell.org/ghcup/sh/bootstrap-haskell.ps1' -UseBasicParsing -OutFile $installer
    Invoke-Tool 'powershell' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $installer, '-Minimal', '-DisableCurl')
    if (-not (Test-Tool 'ghcup')) { throw 'ghcup을 설치했지만 찾을 수 없습니다.' }
}

function Install-Haskell {
    if (-not (Test-Tool 'ghc')) {
        Install-Ghcup
        Invoke-Tool 'ghcup' @('install', 'ghc', $GhcVersion, '--set')
    }
    if (-not (Test-Tool 'cabal')) {
        Install-Ghcup
        Invoke-Tool 'ghcup' @('install', 'cabal', 'recommended', '--set')
    }
}

function Install-Agda {
    if (Test-Tool 'agda') {
        $version = [string](Invoke-Tool 'agda' @('--numeric-version'))
        if ($version -eq $AgdaSeries -or $version.StartsWith("$AgdaSeries.")) { return }
    }
    # 다른 버전의 agda가 이미 있으면 기본값을 바꾸지 않고 전체 경로로 사용합니다.
    Install-Ghcup
    if (-not (Test-Command 'ghcup' @('whereis', 'agda', $AgdaVersion))) {
        Invoke-Tool 'ghcup' @('config', 'add-release-channel', '3rdparty')
        Invoke-Tool 'ghcup' @('install', 'agda', $AgdaVersion, '--no-set')
    }
    $script:Agda = [string](Invoke-Tool 'ghcup' @('whereis', 'agda', $AgdaVersion))
}

# 빈 모듈을 검사해 Agda가 표준 라이브러리를 찾을 수 있는지 확인합니다.
function Test-Stdlib {
    [IO.File]::WriteAllText((Join-Path $Temp 'Probe.agda'), "module Probe where`n")
    Push-Location $Temp
    try { Test-Command $script:Agda @('-i', '.', '-l', "standard-library-$StdlibVersion", 'Probe.agda') }
    finally { Pop-Location }
}

function Install-Stdlib {
    if (Test-Stdlib) { return }
    $lib = Join-Path $StdlibDir 'standard-library.agda-lib'
    if (-not (Test-Path -LiteralPath $lib)) {
        if (-not (Test-Tool 'git')) { throw 'agda-stdlib 설치에 git이 필요합니다.' }
        Invoke-Tool 'git' @('-c', 'advice.detachedHead=false', 'clone', '--quiet', '--depth', '1',
            '--branch', "v$StdlibVersion", 'https://github.com/agda/agda-stdlib.git', $StdlibDir)
    }
    $appDir = [string](Invoke-Tool $script:Agda @('--print-agda-app-dir'))
    $libraries = Join-Path $appDir 'libraries'
    New-Item -ItemType Directory -Force -Path $appDir | Out-Null
    $current = if (Test-Path -LiteralPath $libraries) { [IO.File]::ReadAllText($libraries) } else { '' }
    if (($current -split '\r?\n') -notcontains $lib) {
        # 마지막 줄에 개행이 없으면 기존 항목과 붙지 않도록 개행을 먼저 추가합니다.
        $lead = if ($current -and -not $current.EndsWith("`n")) { "`n" } else { '' }
        [IO.File]::AppendAllText($libraries, "$lead$lib`n")
    }
    if (-not (Test-Stdlib)) { throw "agda-stdlib $StdlibVersion 설정에 실패했습니다. 확인할 파일: $libraries" }
}

function Install-Formatter {
    if (Test-Tool 'fix-whitespace') { return }
    Write-Host 'fix-whitespace 설치 중... (처음 한 번만, 몇 분 걸릴 수 있습니다)'
    $package = "fix-whitespace-$FixWhitespaceVersion"
    if (-not (Test-Command 'cabal' @('info', $package))) { Invoke-Tool 'cabal' @('update') }
    Push-Location $Temp
    try {
        Invoke-Tool 'cabal' @('install', $package, "--installdir=$CabalBin",
            '--install-method=copy', '--overwrite-policy=always')
    } finally { Pop-Location }
}

$savedPath = $env:PATH
$savedEncoding = [Console]::OutputEncoding
$savedLcAll = $env:LC_ALL
New-Item -ItemType Directory -Path $Temp | Out-Null
Push-Location $Root
try {
    # 이미 PATH에 있는 도구를 우선하고, 새로 설치한 도구는 뒤에서 찾습니다.
    $env:PATH = $env:PATH, $GhcupBin, $CabalBin -join $Sep
    # Agda 소스와 메시지의 유니코드가 깨지지 않게 합니다.
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
    if ($OnWindows) { $env:LC_ALL = 'C.UTF-8' }

    Write-Step '1/6 의존성 설치'
    Install-Haskell
    Install-Agda
    Install-Stdlib
    Install-Formatter
    Invoke-Tool $script:Agda @('--version') | Select-Object -First 1
    Invoke-Tool 'ghc' @('--version')

    # fix-whitespace는 절대 경로를 오류 없이 무시하므로 반드시 상대 경로를 넘깁니다.
    $sources = @(Get-ChildItem -Path 'src' -Recurse -File -Filter '*.agda' |
        ForEach-Object { (Resolve-Path -LiteralPath $_.FullName -Relative) -replace '^\.[\\/]', '' })
    if ($sources.Count -eq 0) { throw 'src에 .agda 파일이 없습니다.' }

    Write-Step '2/6 포맷팅'
    Invoke-Tool 'fix-whitespace' $sources

    Write-Step '3/6 린팅 (모든 경고를 오류로 처리)'
    foreach ($file in $sources) {
        Write-Host $file
        Invoke-Tool $script:Agda @('-W', 'error', $file)
    }

    Write-Step '4/6 빌드'
    Invoke-Tool $script:Agda @('--compile', '--compile-dir=build', (Join-Path 'src' 'Main.agda'))

    $exeName = if ($OnWindows) { 'Main.exe' } else { 'Main' }
    $exe = Join-Path (Join-Path $Root 'build') $exeName

    Write-Step '5/6 테스트'
    $actual = (Invoke-Tool $exe @()) -join "`n"
    if ($actual -cne $ExpectedOutput) {
        throw "출력이 다릅니다. 기대: '$ExpectedOutput', 실제: '$actual'"
    }
    Write-Host '통과: 프로그램 출력이 기대값과 같습니다.'

    Write-Step '6/6 실행'
    Invoke-Tool $exe @()
} catch {
    [Console]::Error.WriteLine("오류: $($_.Exception.Message)")
    exit 1
} finally {
    Pop-Location
    $env:PATH = $savedPath
    $env:LC_ALL = $savedLcAll
    [Console]::OutputEncoding = $savedEncoding
    Remove-Item -Recurse -Force -LiteralPath $Temp
}
