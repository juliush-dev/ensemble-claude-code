# Ensemble (ensemble-claude-code) - one-time MCP wiring for the user-scope
# servers: playwright (the curated browser realization) and, with
# -SignedInBrowser, a second browser connection attached to a running signed-in
# Chrome (see THE SIGNED-IN BROWSER below).
# Windows PowerShell 5.1 compatible. ASCII-ONLY FILE, deliberately (PS 5.1 reads
# BOM-less files as ANSI; keep pure ASCII).
#
# WHY A SEPARATE HAND-RUN SCRIPT (not deploy-to-host.ps1):
# Servers register at USER scope in $CLAUDE_CONFIG_DIR\.claude.json (harness
# runtime state that deploy-to-host.ps1 never touches). Run once after deploy,
# and again after an update that changes an entry:
#   powershell -ExecutionPolicy Bypass -File .\wire-mcp.ps1
#
# Each entry is idempotent (removes any existing user-scope entry of that name
# first, then re-adds) and verifies its own footprint, failing loudly if the
# entry did not land where expected.
#
# WINDOWS FOOTGUNS guarded against:
#   1. CLAUDE_CONFIG_DIR write redirect: verified by checking $configFile.
#   2. PS 5.1 native-argument JSON quoting: passes JSON after --% from env vars
#      with double quotes escaped as \".
#   3. npx stdio on Windows: if 'claude mcp list' shows playwright NOT
#      connected, switch to a 'cmd /c npx' wrapper and record it.
#
# THE SIGNED-IN BROWSER, ONLY WITH -SignedInBrowser:
#   powershell -ExecutionPolicy Bypass -File .\wire-mcp.ps1 -SignedInBrowser
# (or: cos wire-mcp -SignedInBrowser). Adds user-scope signed-in-browser for
# the Operator: pinned @playwright/mcp attached over loopback to a Chrome you
# run signed in with --remote-debugging-port (default 9333 via
# -SignedInBrowserPort; the port goes only with the switch). Before wiring,
# checks that settings.json carries the live-reads guard's matcher for this
# server and both run_code denies. Without the switch the script leaves any
# signed-in-browser entry alone; wire-mcp.sh carries none.

param([switch]$SignedInBrowser, [ValidateRange(1, 65535)][int]$SignedInBrowserPort = 9333)

$ErrorActionPreference = 'Stop'

if ($PSBoundParameters.ContainsKey('SignedInBrowserPort') -and -not $SignedInBrowser) {
    Write-Host "-SignedInBrowserPort goes only with -SignedInBrowser; nothing was wired. Add -SignedInBrowser, or drop the port." -ForegroundColor Red
    exit 1
}

$ensembleHome = Join-Path $env:LOCALAPPDATA 'ensemble-claude-code'
if (-not (Test-Path (Join-Path $ensembleHome 'CLAUDE.md'))) {
    Write-Host "Ensemble home not found or incomplete at $ensembleHome - run deploy-to-host.ps1 first."
    exit 1
}

$configFile = Join-Path $ensembleHome '.claude.json'

# playwright: pinned to @playwright/mcp@0.0.77; -y avoids interactive install
# prompts; --isolated starts an ephemeral, credential-free browser profile.
$playwrightJson = '{"type":"stdio","command":"npx","args":["-y","@playwright/mcp@0.0.77","--isolated"]}'

$entries = @(
    @{ Name = 'playwright'; Json = $playwrightJson; Want = '@playwright/mcp@0.0.77'; Label = 'pinned @playwright/mcp@0.0.77, --isolated' }
)

# signed-in-browser: pinned server attached to a running Chrome. Paths use
# forward slashes so they need no escaping in JSON.
if ($SignedInBrowser) {
    $initPage = Join-Path $ensembleHome 'launch\signed-in-browser-init.cjs'
    if (-not (Test-Path -LiteralPath $initPage -PathType Leaf)) {
        Write-Host "signed-in-browser needs $initPage, which is not there - run deploy-to-host.ps1 (cos update) first." -ForegroundColor Red
        exit 1
    }
    # The guard must be in the home before the server is: the live-reads
    # guard's matcher naming this server, and both run_code denies.
    $settingsFile = Join-Path $ensembleHome 'settings.json'
    $guarded = $false
    try {
        $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
        $matchers = @($settings.hooks.PreToolUse | Where-Object { @($_.hooks.command) -match 'guard-live-reads\.sh' } | ForEach-Object { $_.matcher })
        $deny = @($settings.permissions.deny)
        $guarded = (@($matchers -match 'mcp__signed-in-browser').Count -gt 0) -and
            ($deny -contains 'mcp__signed-in-browser__browser_run_code*') -and
            ($deny -contains 'mcp__signed-in-browser__browser_run_code_unsafe')
    } catch { $guarded = $false }
    if (-not $guarded) {
        Write-Host "signed-in-browser needs $settingsFile to carry the live-reads guard's matcher for mcp__signed-in-browser and both of its run_code denies, and it does not (or could not be read). Its settings merge did not land: run deploy-to-host.ps1 (cos update) again with Python 3 present, then this script. Nothing was wired." -ForegroundColor Red
        exit 1
    }
    $browserArgs = @(
        '-y', '@playwright/mcp@0.0.77',
        '--cdp-endpoint', "http://127.0.0.1:$SignedInBrowserPort",
        '--init-page', ($initPage -replace '\\', '/'),
        '--snapshot-mode', 'none',
        '--output-dir', ((Join-Path $env:LOCALAPPDATA 'Temp\ensemble-signed-in-browser') -replace '\\', '/'),
        '--output-max-size', '1000000'
    )
    $entries += @{
        Name = 'signed-in-browser'; Want = ($browserArgs -join ' ')
        Label = "pinned @playwright/mcp@0.0.77, attached to the Chrome on 127.0.0.1:$SignedInBrowserPort, for the Operator"
        Json = ('{"type":"stdio","command":"npx","args":["' + ($browserArgs -join '","') + '"]}')
    }
}

function Read-HomeConfig {
    if (-not (Test-Path $configFile)) { return $null }
    try { return (Get-Content $configFile -Raw | ConvertFrom-Json) } catch { return $null }
}

function Get-Entry($cfg, $name) {
    if ($null -eq $cfg -or $null -eq $cfg.mcpServers) { return $null }
    $p = $cfg.mcpServers.PSObject.Properties[$name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

$prev = $env:CLAUDE_CONFIG_DIR
try {
    $env:CLAUDE_CONFIG_DIR = $ensembleHome

    foreach ($e in $entries) {
        $name = $e.Name
        Write-Host ""

        $existing = Get-Entry (Read-HomeConfig) $name
        if ($null -ne $existing) {
            Write-Host "Existing $name entry found; removing it first (idempotent re-wire)."
            $eap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            claude mcp remove $name --scope user 2>$null | Out-Null
            $ErrorActionPreference = $eap
        }

        Write-Host "Registering $name at user scope ($($e.Label))..."
        $env:ENSEMBLE_WIRE_NAME = $name
        $env:ENSEMBLE_WIRE_JSON = $e.Json -replace '"', '\"'
        claude --% mcp add-json %ENSEMBLE_WIRE_NAME% "%ENSEMBLE_WIRE_JSON%" --scope user

        Write-Host "Verifying the $name entry landed in $configFile ..."
        if (-not (Test-Path $configFile)) {
            Write-Host "FOOTPRINT FAIL: $configFile does not exist." -ForegroundColor Red
            Write-Host "add-json may have written to the default ~\.claude.json instead of the" -ForegroundColor Red
            Write-Host "CLAUDE_CONFIG_DIR home (footgun 1 - undocumented write redirect). Check" -ForegroundColor Red
            Write-Host "'claude mcp list' and your ~\.claude.json, then report back." -ForegroundColor Red
            exit 1
        }
        $entry = Get-Entry (Read-HomeConfig) $name
        if (-not $entry) {
            Write-Host "FOOTPRINT FAIL: no mcpServers.$name entry in $configFile (or the file could not be parsed)." -ForegroundColor Red
            Write-Host "The write did not land where expected (footgun 1 or 2)." -ForegroundColor Red
            exit 1
        }
        $argsText = ($entry.args -join ' ')
        if (-not $argsText.Contains($e.Want)) {
            Write-Host "FOOTPRINT FAIL: $name entry present but its args do not carry $($e.Want)." -ForegroundColor Red
            Write-Host "  args: $argsText" -ForegroundColor Red
            exit 1
        }
        Write-Host "OK: mcpServers.$name present and carrying $($e.Want)."
        Write-Host "  args: $argsText"
    }
    Remove-Item Env:\ENSEMBLE_WIRE_NAME, Env:\ENSEMBLE_WIRE_JSON -ErrorAction SilentlyContinue

    Write-Host ""
    Write-Host "claude mcp list (for your eyes - confirm 'playwright' shows connected):"
    $eap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        claude mcp list 2>&1 | ForEach-Object { Write-Host "$_" }
    } catch {
        Write-Host "claude mcp list did not run ($($_.Exception.Message)); the entries above are verified regardless."
    } finally {
        $ErrorActionPreference = $eap
    }
    Write-Host ""
    Write-Host "If playwright shows NOT connected, see footgun 3 in this script's header (cmd /c)."
    Write-Host "Then start a session and confirm the playwright tools appear and prompt (in the main session every playwright call asks, through the live-reads guard)."
    if ($SignedInBrowser) {
        Write-Host "signed-in-browser: 'connected' above means the server starts, not that it reached a browser. Its first call needs the Chrome on port $SignedInBrowserPort to be running."
    }
}
finally {
    $env:CLAUDE_CONFIG_DIR = $prev
}
exit 0
