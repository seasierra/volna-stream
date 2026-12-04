# Builds VolnaStream as a single portable executable, dist\VolnaStream.exe.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$flutter = if (Get-Command flutter -ErrorAction SilentlyContinue) { 'flutter' } else { "$env:USERPROFILE\flutter\bin\flutter.bat" }
& $flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw 'the app did not build' }
$app = Join-Path $PSScriptRoot 'build\windows\x64\runner\Release'

# The Visual C++ runtime travels along, for PCs that do not have it.
$studio = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath
$runtime = Get-ChildItem "$studio\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory | Sort-Object FullName | Select-Object -Last 1
if (-not $runtime) { throw 'the Visual C++ redistributable files were not found' }
foreach ($name in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') { Copy-Item (Join-Path $runtime.FullName $name) $app }

$env:VOLNA_BUNDLE = $app
$target = if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { Join-Path $PSScriptRoot 'portable\target' }
cargo build --release --manifest-path portable\Cargo.toml --target-dir $target
if ($LASTEXITCODE -ne 0) { throw 'the portable launcher did not build' }
New-Item -ItemType Directory -Force dist | Out-Null
Copy-Item (Join-Path $target 'release\VolnaStream.exe') dist\
Get-Item dist\VolnaStream.exe | Select-Object FullName, @{n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } }
