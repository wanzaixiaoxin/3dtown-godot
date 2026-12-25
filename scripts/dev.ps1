param(
    [Parameter(Position = 0)]
    [ValidateSet("help", "edit", "run", "inspect", "import", "check", "test", "audit", "benchmark", "capture", "pack", "export", "bio")]
    [string]$Action = "help",

    [string]$GodotPath = "",
    [string]$TimePreset = "night",
    [string]$GodotVersion = "4.8-stable",
    [switch]$InstallTemplates,
    [string[]]$ExtraArgs = @(),
    [string]$BioArgs = ""
)

$ErrorActionPreference = "Continue"
$ProjectRoot = Split-Path -Parent $PSScriptRoot

function Show-Help {
    Write-Host ""
    Write-Host "3D Town PC dev helper (Godot 4.8, Windows)"
    Write-Host "Usage: powershell -File scripts/dev.ps1 <action> [options]"
    Write-Host ""
    Write-Host "Actions:"
    Write-Host "  edit        Open project in Godot editor (detached)"
    Write-Host "  run         Run the game (detached)"
    Write-Host "  inspect     Launch standalone NPC Inspector directly (skips loading the city)"
    Write-Host "  import      Headless import assets and refresh .godot cache"
    Write-Host "  check       Full headless check: import + freeze + self_test + audit + smoke"
    Write-Host "  test        Run self_test.tscn only (headless, exit code non-zero on failure)"
    Write-Host "  audit       Run scene/traffic/NPC audit (headless)"
    Write-Host "  benchmark   Run benchmark.tscn with --no-vsync (use -TimePreset noon for daytime)"
    Write-Host "  capture     Render viewpoint screenshots into proof/"
    Write-Host "  bio         LLM offline biography writer (use root bio.bat --status or --workers 6 for direct flags)"
    Write-Host "  pack        Export Windows data pack build/pc/Town.pck (no export templates needed)"
    Write-Host "  export      Export Windows release exe build/pc/Town.exe (needs export templates;"
    Write-Host "              pass -InstallTemplates to download and install them automatically)"
    Write-Host ""
    Write-Host "Options:"
    Write-Host "  -GodotPath <exe>     Explicit path to Godot_v4.8-stable_win64.exe"
    Write-Host "  -GodotVersion <ver>  Godot version tag for template download (default 4.8-stable)"
    Write-Host "  -TimePreset <name>   Benchmark time preset: morning/noon/afternoon/night (default night)"
    Write-Host "  -ExtraArgs <a,b>     Extra command line args forwarded to benchmark"
    Write-Host ""
    Write-Host "Env: set GODOT=<path-to-Godot.exe> to skip auto detection."
    Write-Host "Or use root wrappers: edit.bat, run.bat, check.bat, benchmark.bat, capture.bat, export_pc.bat, dev.bat"
}

function Resolve-GodotExe {
    param([bool]$PreferConsole)
    $candidates = @()
    if ($GodotPath -ne "") { $candidates += $GodotPath }
    if ($env:GODOT -and $env:GODOT -ne "") { $candidates += $env:GODOT }
    foreach ($cmd in @("godot", "godot4")) {
        $found = Get-Command $cmd -ErrorAction SilentlyContinue
        if ($found -and $found.Source) { $candidates += $found.Source }
    }
    $candidates += @(
        "E:\Download\Godot_v4.8\Godot_v4.8-stable_win64.exe",
        "D:\Godot\Godot_v4.8-stable_win64.exe",
        "C:\Godot\Godot_v4.8-stable_win64.exe"
    )
    foreach ($dir in @("E:\Download", "D:\", "C:\")) {
        if (Test-Path $dir) {
            $glob = Get-ChildItem -Path $dir -Filter "Godot*.exe" -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 5
            foreach ($g in $glob) { $candidates += $g.FullName }
        }
    }
    foreach ($c in $candidates) {
        if (-not $c -or -not (Test-Path $c)) { continue }
        if ($PreferConsole -and $c -notlike "*_console.exe") {
            $sibling = [System.IO.Path]::Combine([System.IO.Path]::GetDirectoryName($c), [System.IO.Path]::GetFileNameWithoutExtension($c) + "_console.exe")
            if (Test-Path $sibling) { return (Resolve-Path $sibling).Path }
        }
        return (Resolve-Path $c).Path
    }
    throw "Godot executable not found. Set environment variable GODOT to Godot_v4.8-stable_win64.exe or pass -GodotPath."
}

function Invoke-GodotHeadless {
    param([string[]]$ArgsList, [string]$MustContain = "")
    $exe = Resolve-GodotExe -PreferConsole $true
    Write-Host ("[GODOT] " + $exe + " " + ($ArgsList -join " "))
    $tmpOut = Join-Path $env:TEMP ("godot_out_" + [guid]::NewGuid().ToString("N") + ".log")
    $tmpErr = Join-Path $env:TEMP ("godot_err_" + [guid]::NewGuid().ToString("N") + ".log")
    $argLine = ($ArgsList | ForEach-Object {
        if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
    }) -join ' '
    $cmdLine = '"' + $exe + '" ' + $argLine + ' > "' + $tmpOut + '" 2> "' + $tmpErr + '"'
    cmd.exe /c $cmdLine | Out-Null
    $code = $LASTEXITCODE
    $outA = if (Test-Path $tmpOut) { Get-Content $tmpOut -Raw } else { "" }
    $outB = if (Test-Path $tmpErr) { Get-Content $tmpErr -Raw } else { "" }
    Remove-Item $tmpOut, $tmpErr -Force -ErrorAction SilentlyContinue
    $out = [string]$outA + [string]$outB
    Write-Host $out
    if ($code -ne 0) {
        throw ("Godot exited with code " + $code)
    }
    if ($out -match "SCRIPT ERROR" -or $out -match "Parse Error" -or $out -match "SHADER ERROR") {
        throw "Godot output contains script/shader errors (see above)."
    }
    if ($MustContain -ne "" -and $out -notmatch [regex]::Escape($MustContain)) {
        throw ("Expected marker missing in output: " + $MustContain)
    }
}

function Ensure-Templates {
    param([string]$Ver)
    $ErrorActionPreference = "Stop"
    $verNum = $Ver.Replace("-stable", ".stable").Replace("-beta", ".beta")
    $tplDir = Join-Path $env:APPDATA ("Godot\export_templates\" + $verNum)
    $winTpl = Join-Path $tplDir "windows_release_x86_64.exe"
    if (Test-Path $winTpl) { return $true }
    if (-not $InstallTemplates) { return $false }

    # Cross-process mutex: if user starts a second run while one is downloading, wait and reuse result.
    $mutex = New-Object System.Threading.Mutex($false, "Local\GodotExportTemplatesInstallMutex")
    $locked = $false
    $work = Join-Path $env:TEMP ("godot_tpl_work_" + [guid]::NewGuid().ToString("N"))
    try {
        $locked = $mutex.WaitOne(1800000)
        if (Test-Path $winTpl) { return $true }
        New-Item -ItemType Directory -Force -Path $work | Out-Null
        $zipPath = Join-Path $work "templates.zip"
        $extractDir = Join-Path $work "extracted"
        $url = "https://github.com/godotengine/godot/releases/download/" + $Ver + "/Godot_v" + $Ver + "_export_templates.tpz"
        Write-Host ("Downloading Godot export templates " + $Ver + " (about 1 GB) ...")
        Write-Host "This runs once. Do not start another copy in parallel."
        & curl.exe -sS -L --fail --retry 3 --ssl-no-revoke --connect-timeout 30 -o $zipPath $url
        if ($LASTEXITCODE -ne 0) {
            throw ("curl download failed with exit code " + $LASTEXITCODE)
        }
        if (-not (Test-Path $zipPath) -or (Get-Item $zipPath).Length -lt 50MB) {
            throw "Downloaded template archive is missing or unexpectedly small."
        }
        Write-Host "Download complete. Extracting templates..."
        Expand-Archive -Path $zipPath -DestinationPath $extractDir -Force
        $srcWin = Join-Path $extractDir "templates\windows_release_x86_64.exe"
        if (-not (Test-Path $srcWin)) {
            throw "Extracted archive does not contain templates/windows_release_x86_64.exe (unexpected archive layout)."
        }
        New-Item -ItemType Directory -Force -Path $tplDir | Out-Null
        Copy-Item -Path (Join-Path $extractDir "templates\*") -Destination $tplDir -Recurse -Force
        if (-not (Test-Path $winTpl)) {
            throw "Template installation copy did not produce windows_release_x86_64.exe."
        }
        Write-Host ("Templates installed to " + $tplDir)
        return $true
    } finally {
        if (Test-Path $work) { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
        if ($locked) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

switch ($Action) {
    "help" {
        Show-Help
        exit 0
    }
    "edit" {
        $exe = Resolve-GodotExe -PreferConsole $false
        Start-Process -FilePath $exe -ArgumentList @("--editor", "--path", $ProjectRoot)
        Write-Host "Editor launched."
        exit 0
    }
    "run" {
        $exe = Resolve-GodotExe -PreferConsole $false
        Start-Process -FilePath $exe -ArgumentList (@("--path", $ProjectRoot) + $ExtraArgs)
        Write-Host "Game launched."
        exit 0
    }
    "inspect" {
        $exe = Resolve-GodotExe -PreferConsole $false
        Start-Process -FilePath $exe -ArgumentList @("--path", $ProjectRoot, "res://inspector/npc_inspector.tscn")
        Write-Host "NPC Inspector launched (standalone)."
        exit 0
    }
    "import" {
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "--import")
        exit 0
    }
    "check" {
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "--import")
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "--script", "res://tools/check_freeze.gd") -MustContain "coverage: 100%"
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "res://tools/self_test.tscn") -MustContain "failed=0"
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "res://tools/society_test.tscn") -MustContain "failed=0"
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "res://tools/audit.tscn") -MustContain "AUDIT_NPC_MOTION"
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "--quit-after", "30")
        Write-Host "ALL CHECKS PASSED"
        exit 0
    }
    "test" {
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "res://tools/self_test.tscn") -MustContain "failed=0"
        exit 0
    }
    "audit" {
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "res://tools/audit.tscn") -MustContain "AUDIT_NPC_MOTION"
        exit 0
    }
    "benchmark" {
        $exe = Resolve-GodotExe -PreferConsole $true
        $all = @("--path", $ProjectRoot, "res://tools/benchmark.tscn", "--", "--no-vsync", ("--time=" + $TimePreset)) + $ExtraArgs
        Write-Host ("[GODOT] " + $exe + " " + ($all -join " "))
        & $exe @all
        exit $LASTEXITCODE
    }
    "capture" {
        $exe = Resolve-GodotExe -PreferConsole $true
        & $exe --path $ProjectRoot res://tools/capture.tscn
        exit $LASTEXITCODE
    }
    "bio" {
        $pyArgs = @((Join-Path $ProjectRoot "scriptsio_forge.py"))
        if ($BioArgs -ne "") { $pyArgs += ($BioArgs -split "\s+") }
        $pyArgs += $ExtraArgs
        & python @pyArgs
        exit $LASTEXITCODE
    }

    "pack" {
        $outDir = Join-Path $ProjectRoot "build\pc"
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
        $pck = Join-Path $outDir "Town.pck"
        if (Test-Path $pck) { Remove-Item $pck -Force }
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "--export-pack", "Windows Desktop", $pck)
        if (-not (Test-Path $pck)) { throw "Export pack file was not produced." }
        Write-Host ("Pack OK: " + $pck + " (" + [math]::Round((Get-Item $pck).Length / 1MB, 1) + " MB)")
        exit 0
    }
    "export" {
        $ok = $false
        try {
            $ok = Ensure-Templates -Ver $GodotVersion
        } catch {
            Write-Host ("Template setup failed: " + $_.Exception.Message)
            exit 1
        }
        if (-not $ok) {
            Write-Host "Export templates are NOT installed on this machine."
            Write-Host "Options to install them:"
            Write-Host "  1) Run this script again with -InstallTemplates (downloads official 4.8 templates)"
            Write-Host "  2) Or open Godot Editor -> Editor -> Manage Export Templates -> Download and Install"
            Write-Host "You can also run 'dev.ps1 pack' right now to produce build/pc/Town.pck without templates."
            exit 2
        }
        $outDir = Join-Path $ProjectRoot "build\pc"
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
        $exeOut = Join-Path $outDir "Town.exe"
        Invoke-GodotHeadless -ArgsList @("--headless", "--path", $ProjectRoot, "--export-release", "Windows Desktop", $exeOut)
        if (-not (Test-Path $exeOut)) { throw "Exported exe was not produced." }
        Write-Host ("Export OK: " + $exeOut)
        exit 0
    }
}
