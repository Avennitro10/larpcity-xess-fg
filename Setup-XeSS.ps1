param(
    [Parameter(Mandatory=$true)][string]$BaseLarpDirectory,
    [Parameter(Mandatory=$true)][string]$Destination,
    [string]$SdkZip
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$base = (Resolve-Path -LiteralPath $BaseLarpDirectory).Path
$dest = [IO.Path]::GetFullPath($Destination)
if (Test-Path -LiteralPath $dest) { throw "Destination must be a new directory: $dest" }
if (!(Test-Path -LiteralPath (Join-Path $base 'bin\larp.exe'))) { throw 'Select the root of an extracted official LarpCity FULL package.' }
if (!(Get-Command cargo -ErrorAction SilentlyContinue)) { throw 'Install Rust and Visual Studio C++ Build Tools with the Windows SDK first.' }
$stage = Join-Path ([IO.Path]::GetTempPath()) ("larp-xess-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
if (!$SdkZip) {
    $SdkZip = Join-Path $stage 'XeSS_SDK_3.0.2.zip'
    $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/intel/xess/releases/tags/v3.0.2' -Headers @{'User-Agent'='LarpCity-XeSS-Setup'}
    $asset = @($release.assets | Where-Object { $_.name -eq 'XeSS_SDK_3.0.2.zip' })
    if ($asset.Count -ne 1 -or $asset[0].browser_download_url -notlike 'https://github.com/intel/xess/releases/download/v3.0.2/*') {
        throw 'Official SDK asset not uniquely resolved; use -SdkZip with the official SDK file.'
    }
    Invoke-WebRequest -UseBasicParsing -Uri $asset[0].browser_download_url -OutFile $SdkZip
}
$expected = '88B8A373F30E33F3558A77A93E634F11B8132FC3047EA1A8EDEEAD32B8471990'
if ((Get-FileHash -LiteralPath $SdkZip -Algorithm SHA256).Hash -ne $expected) { throw 'SDK archive hash differs from the tested official 3.0.2 archive; verify the download.' }
$sdk = Join-Path $stage 'sdk'
Expand-Archive -LiteralPath $SdkZip -DestinationPath $sdk
$env:XESS_SDK_ROOT = $sdk
Push-Location -LiteralPath $root
try {
    cargo build --locked -p larp --features xess-fg --release
    if ($LASTEXITCODE -ne 0) { throw "Cargo build failed ($LASTEXITCODE)." }
} finally { Pop-Location }
New-Item -ItemType Directory -Path $dest | Out-Null
New-Item -ItemType Directory -Path (Join-Path $dest 'bin') | Out-Null
Get-ChildItem -LiteralPath (Join-Path $base 'bin') -Force | Where-Object Name -NotIn 'shader-replace','larp.exe' | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $dest 'bin') -Recurse }
foreach ($name in 'configure.cmd','series-s.cmd','series-x.cmd','controls.example.ini','options.ini','LICENSE.txt') {
    $p = Join-Path $base $name
    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination $dest }
}
Copy-Item -LiteralPath (Join-Path $root 'target\release\larp.exe') -Destination (Join-Path $dest 'bin\larp.exe') -Force

Copy-Item -LiteralPath (Join-Path $root 'target\shader-replace') -Destination (Join-Path $dest 'bin') -Recurse
foreach ($name in 'libxess_fg.dll','libxell.dll') {
    Copy-Item -LiteralPath (Join-Path (Join-Path $sdk 'bin') $name) -Destination (Join-Path $dest 'bin') -Force
}
$notices = Join-Path $dest 'licenses\intel-xess'
New-Item -ItemType Directory -Path $notices -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $sdk 'LICENSE.txt'),(Join-Path $sdk 'third-party-programs.txt') -Destination $notices
'LARP_REFLEX_SLEEP=1' | Set-Content -LiteralPath (Join-Path $dest 'user.env') -Encoding ascii
Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination (Join-Path $dest 'LICENSE-LARP-GPL.txt')
Write-Host "Clean setup complete: $dest"
Write-Host 'Run configure.cmd. Select Intel XeSS-FG in Frame Generator, set 2x and restart.'
