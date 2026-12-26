<#
U1 Scan Studio setup: a private Python 3.10 environment in .venv (uv, no system Python needed), the packages,
optionally the model-building packages (NVIDIA, or AMD Radeon RX 7000 / 9000 graphics card), and a Start menu / desktop shortcut.
  powershell -ExecutionPolicy Bypass -File setup.ps1 [-Gpu auto|yes|no] [-NoShortcut]
Run again any time: it only adds what is missing.
#>
param([ValidateSet("auto", "yes", "no")][string]$Gpu = "auto", [switch]$NoShortcut)
# Windows PowerShell 5.1 turns a native program's stderr (uv's progress lines) into errors: "Stop" would abort on
# them, so cmdlets get -ErrorAction Stop and native programs are checked by exit code
$ErrorActionPreference = "Continue"
$AppDir = $PSScriptRoot
Set-Location $AppDir
New-Item -ItemType Directory -Force (Join-Path $AppDir ".tools") | Out-Null
Start-Transcript -Path (Join-Path $AppDir ".tools\setup.log") -Append | Out-Null
trap { Write-Host "Setup failed: $_" -ForegroundColor Red; Write-Host "Log: $AppDir\.tools\setup.log"; Stop-Transcript | Out-Null; exit 1 }
function Step($t) { Write-Host ""; Write-Host "== $t" -ForegroundColor Yellow }

# 1. uv (a small Python installer, kept inside the app folder)
$UvDir = Join-Path $AppDir ".tools\uv"; $Uv = Join-Path $UvDir "uv.exe"
if (-not (Test-Path $Uv)) {
    Step "Downloading uv"
    New-Item -ItemType Directory -Force $UvDir -ErrorAction Stop | Out-Null
    $zip = Join-Path $env:TEMP "uv-x86_64-pc-windows-msvc.zip"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = "SilentlyContinue"   # PowerShell 5.1's progress bar makes the download very slow
    Invoke-WebRequest "https://github.com/astral-sh/uv/releases/download/0.13.9/uv-x86_64-pc-windows-msvc.zip" -OutFile $zip -UseBasicParsing -ErrorAction Stop
    Expand-Archive $zip -DestinationPath $UvDir -Force -ErrorAction Stop; Remove-Item $zip
}
$env:UV_PYTHON_INSTALL_DIR = Join-Path $AppDir ".tools\python"
$env:UV_CACHE_DIR = Join-Path $AppDir ".tools\cache"

# 2. Python 3.10 + packages
$Py = Join-Path $AppDir ".venv\Scripts\python.exe"
if (-not (Test-Path $Py)) { Step "Python 3.10"; & $Uv venv .venv --python cpython-3.10-windows-x86_64 --managed-python; if ($LASTEXITCODE) { throw "uv venv failed" } }
Step "Packages"
& $Uv pip install --python $Py -r requirements.txt; if ($LASTEXITCODE) { throw "package install failed" }

# 3. model building: an NVIDIA graphics card (CUDA), or an AMD Radeon RX 7000 / 9000 (RDNA 3 / 4, ROCm)
$hasNvidia = $null -ne (Get-Command nvidia-smi -ErrorAction SilentlyContinue)
# by name: older Radeons and a Ryzen's own graphics ("AMD Radeon(TM) Graphics") are not covered
$amd = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Where-Object { $_ -match 'Radeon (RX|PRO W|AI PRO R)\s?[79]\d{3}' })
$hasAmd = $amd.Count -gt 0
$choice = Join-Path $AppDir ".tools\gpu_choice.txt"   # written by the installer (its "Build 3D models on this PC" box)
if ($Gpu -eq "auto" -and (Test-Path $choice)) { $Gpu = (Get-Content $choice -Raw).Trim() }
if ($Gpu -eq "auto") { $Gpu = $(if ($hasNvidia -or $hasAmd) { "yes" } else { "no" }) }
if ($Gpu -eq "yes" -and -not $hasNvidia -and -not $hasAmd) { Write-Host "No NVIDIA driver (nvidia-smi) or AMD Radeon RX 7000 / 9000 found: skipping model building. Scans can be exported and built on another PC." -ForegroundColor DarkYellow; $Gpu = "no" }
if ($Gpu -eq "yes" -and -not $hasNvidia) {
    $family = $(if ($amd[0] -match '(RX|PRO W)\s?7') { "gfx110X-all" } else { "gfx120X-all" })   # RDNA 3 / RDNA 4
    Step "Model building for the $($amd[0]) (PyTorch with ROCm, about 2 GB)"
    & $Uv pip install --python $Py --index-strategy unsafe-best-match --extra-index-url "https://repo.amd.com/rocm/whl/$family" -r requirements-gpu-rocm-win.txt; if ($LASTEXITCODE) { throw "GPU package install failed" }
    & $Py tools\amd_windows.py headers   # for the faster compiled mode; without them it is only slower
    Step "Testing the graphics card (a few minutes)"
    & $Py -u tools\gpu_test.py; $test = $LASTEXITCODE
    if ($test -eq 2) { & $Uv pip uninstall --python $Py triton-windows; Write-Host "Model building works, without the faster compiled mode (that also needs Visual Studio's Build Tools for C++)." -ForegroundColor DarkYellow }
    elseif ($test) { Write-Host "The graphics card test failed. An older AMD driver (Adrenalin) can be the cause. Scanning works without it." -ForegroundColor Red }
} elseif ($Gpu -eq "yes") {
    Step "Model building (PyTorch with CUDA, about 3 GB)"
    & $Uv pip install --python $Py --index-strategy unsafe-best-match -r requirements-gpu.txt; if ($LASTEXITCODE) { throw "GPU package install failed" }
    & $Py -c "import torch; print('CUDA:', torch.cuda.is_available(), torch.cuda.get_device_name(0) if torch.cuda.is_available() else '')"
} else { Write-Host "Model building not installed: this PC scans; export scans to build them on a PC with an NVIDIA or a recent AMD card." }

# 4. shortcuts
if (-not $NoShortcut) {
    Step "Shortcuts"
    $ws = New-Object -ComObject WScript.Shell
    foreach ($dir in @([Environment]::GetFolderPath("Programs"), [Environment]::GetFolderPath("Desktop"))) {
        $s = $ws.CreateShortcut((Join-Path $dir "U1 Scan Studio.lnk"))
        $s.TargetPath = Join-Path $AppDir ".venv\Scripts\pythonw.exe"; $s.Arguments = "`"$AppDir\app\desktop.py`""
        $s.WorkingDirectory = $AppDir; $s.IconLocation = "$AppDir\app\icon.ico"; $s.Save()
    }
}
Remove-Item (Join-Path $AppDir ".tools\setup_pending") -ErrorAction SilentlyContinue
Step "Done. Start U1 Scan Studio from the Start menu or the desktop."
Stop-Transcript | Out-Null
