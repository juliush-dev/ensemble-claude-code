# Ensemble (ensemble-claude-code) - one-time MCP wiring for the user-scope
# servers: playwright (the curated browser realization), with -Heptabase the
# curated Heptabase pair (see THE HEPTABASE PAIR below), and with
# -SignedInBrowser a second browser connection (see THE SIGNED-IN BROWSER
# below).
# Windows PowerShell 5.1 compatible. ASCII-ONLY FILE, deliberately (PS 5.1 reads
# BOM-less files as ANSI; keep pure ASCII).
#
# WHY A SEPARATE HAND-RUN SCRIPT (not deploy-to-host.ps1):
# Servers register at USER scope, which the harness stores in
# $CLAUDE_CONFIG_DIR\.claude.json - harness runtime state that deploy-to-host.ps1
# deliberately never touches (same boundary as login/session state). The staged
# .mcp.json at the config-home root is NOT a harness-read location for user scope
# (project scope reads .mcp.json from the WORKING directory only). This script
# writes the user-scope entries instead. Run it ONCE, in YOUR OWN PowerShell,
# after deploy, and again after an update that changes an entry:
#   powershell -ExecutionPolicy Bypass -File .\wire-mcp.ps1
#
# Each entry is idempotent (any existing user-scope entry of that name is
# removed, then the entry is added again) and each verifies its own footprint,
# by name and by its version string, failing loudly if the entry did not land
# where expected. NOTE: the self-verify confirms playwright's version string
# (@playwright/mcp@0.0.77), signed-in-browser excepted, whose whole argument
# list it checks; if you ever edit this script, extend the verify to also check
# playwright's --isolated and -y, or re-verify those by eye.
#
# WINDOWS FOOTGUNS this script guards against (each undocumented; each caught by
# the verify step - if one bites, adjust here and note the divergence in this
# script's own output or report it upstream, do not silently wonder):
#   1. Whether CLAUDE_CONFIG_DIR redirects add-json WRITES (docs only promise it
#      redirects reads). If an entry lands in the default ~\.claude.json instead,
#      the verify below says so explicitly.
#   2. JSON quoting: PS 5.1's legacy native-argument quoting leaves an argument
#      holding both a double quote and a space unwrapped, so it splits at the
#      space, and it double-wraps one that already starts with a quote (both
#      probed). So each entry's JSON is handed to claude after the
#      stop-parsing token --%, from an environment variable, its double quotes
#      escaped as \"; PowerShell passes that text verbatim. If add-json reports
#      a JSON parse error, the escaping needs adjusting for your PS build.
#   3. npx stdio servers on native Windows sometimes need a "cmd /c" wrapper
#      (command "cmd", args "/c","npx",...) instead of bare "npx". The doc examples
#      use bare "npx -y"; the playwright entry does too. If "claude mcp list"
#      shows playwright NOT connected, switch to the cmd /c form and record it.
#
# THE HEPTABASE PAIR, ONLY WITH -Heptabase:
#   powershell -ExecutionPolicy Bypass -File .\wire-mcp.ps1 -Heptabase
# (or: cos wire-mcp -Heptabase). It adds two user-scope HTTP entries for the
# official Heptabase MCP server, https://api.heptabase.com/mcp, signed in by
# browser OAuth: heptabase, pinned to the scopes space:read space:write, for
# the Operator, and heptabase-read, pinned to space:read, for the Scout. A
# read-only connection hides the write tools. Claude Code keys each stored
# sign-in by entry name plus the entry's type, URL and headers, so the two
# entries keep separate sign-ins. Without the switch the script leaves any
# Heptabase entry alone. The bash twin, wire-mcp.sh, carries no Heptabase
# entry by decision, nor the signed-in browser (below): each is wired on a
# Windows home that opts in.
# Removing a remote entry deletes its stored sign-in, so an HTTP entry that
# already matches (type, URL and scopes) is left in place, never re-added; one
# that differs is re-added and must be signed in again. Signing in is yours:
# start a session, run /mcp, select each entry and finish the browser flow.
#
# THE SIGNED-IN BROWSER, ONLY WITH -SignedInBrowser:
#   powershell -ExecutionPolicy Bypass -File .\wire-mcp.ps1 -SignedInBrowser
# (or: cos wire-mcp -SignedInBrowser). It adds the user-scope entry
# signed-in-browser, for the Operator: the same pinned @playwright/mcp,
# attached over loopback to a Chrome you already run and are signed in to,
# where playwright starts an empty --isolated browser of its own.
# -SignedInBrowserPort names that Chrome's remote debugging port, and it must
# be the port your Chrome was started with (--remote-debugging-port). 9333 is
# only the default because the first home this was wired for starts its Chrome
# there. The port goes only with the switch; alone it stops the script. The
# switch starts no Chrome and opens no port: while none answers there, each
# call on the connection fails and the session goes on. Before wiring, the
# switch checks that the home's settings.json carries the live-reads guard's
# matcher for this server and both of its run_code denies; a deploy whose
# settings merge did not run (Python missing, a failed merge) leaves the old
# file, and the server would then run unguarded, so the script stops instead.
#   --init-page        the home's launch\signed-in-browser-init.cjs, which
#                      gives the file picker and downloads back to whoever uses
#                      the window (its own header says why)
#   --snapshot-mode    none, so no copy of a signed-in page is written to disk
#                      after each act
#   --output-dir       a folder under your local Temp, outside any project,
#                      for unnamed files: screenshots, and a console log per
#                      tab, other people's tabs included, written as their
#                      lines arrive
#   --output-max-size  1000000 bytes. After each call the server deletes the
#                      folder's oldest files, console logs included (observed
#                      with 0.0.77), until it is under that size, sparing the
#                      files that call wrote. The files are copies: a
#                      screenshot comes back in the reply and console lines
#                      through browser_console_messages, so the folder needs to
#                      hold little. Between calls a console log keeps growing,
#                      and what is there after the last call stays until a
#                      later call or your own cleanup: nothing else removes it.
# Without the switch the script leaves the entry alone, and wire-mcp.sh
# carries none, as with Heptabase.

param([switch]$Heptabase, [switch]$SignedInBrowser, [ValidateRange(1, 65535)][int]$SignedInBrowserPort = 9333)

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

# playwright: pinned to the audited artifact (@playwright/mcp@0.0.77); -y so npx
# never blocks on an install prompt in a non-interactive stdio child; --isolated
# for an ephemeral, credential-free browser profile.
$playwrightJson = '{"type":"stdio","command":"npx","args":["-y","@playwright/mcp@0.0.77","--isolated"]}'

# NO provenance or other custom keys inside any entry - .claude.json is
# harness-owned; the rationale for this wiring lives in this script's header,
# never in-entry.
$entries = @(
    @{ Name = 'playwright'; Kind = 'stdio'; Json = $playwrightJson; Want = '@playwright/mcp@0.0.77'; Label = 'pinned @playwright/mcp@0.0.77, --isolated' }
)

# heptabase and heptabase-read: one URL, two pinned scope sets, two sign-ins.
$heptabaseUrl = 'https://api.heptabase.com/mcp'
if ($Heptabase) {
    foreach ($hb in @(
        @{ Name = 'heptabase';      Scopes = 'space:read space:write'; Label = 'official Heptabase MCP, scopes space:read space:write, for the Operator' },
        @{ Name = 'heptabase-read'; Scopes = 'space:read';             Label = 'official Heptabase MCP, scope space:read only, for the Scout' }
    )) {
        $entries += @{
            Name = $hb.Name; Kind = 'http'; Url = $heptabaseUrl; Scopes = $hb.Scopes; Label = $hb.Label
            Json = ('{"type":"http","url":"' + $heptabaseUrl + '","oauth":{"scopes":"' + $hb.Scopes + '"}}')
        }
    }
}

# signed-in-browser: the pinned server attached to a running Chrome. Both paths
# are resolved here, at run time, and written with forward slashes, which need
# no escaping in JSON.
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
        Name = 'signed-in-browser'; Kind = 'stdio'; Want = ($browserArgs -join ' ')
        Label = "pinned @playwright/mcp@0.0.77, attached to the Chrome on 127.0.0.1:$SignedInBrowserPort, for the Operator"
        Json = ('{"type":"stdio","command":"npx","args":["' + ($browserArgs -join '","') + '"]}')
    }
}

# True when an existing HTTP entry is already the one wanted: type, URL and
# pinned scopes all equal.
function Test-HttpEntry($entry, $e) {
    if ($null -eq $entry) { return $false }
    $scopes = $null
    if ($null -ne $entry.oauth) { $scopes = $entry.oauth.scopes }
    return (($entry.type -eq 'http') -and ($entry.url -eq $e.Url) -and ($scopes -eq $e.Scopes))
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

        # An HTTP entry that already matches stays: removing a remote entry
        # deletes its stored sign-in.
        $existing = Get-Entry (Read-HomeConfig) $name
        if (($e.Kind -eq 'http') -and (Test-HttpEntry $existing $e)) {
            Write-Host "OK: mcpServers.$name already wired as wanted ($($e.Label)); left in place, its sign-in kept."
            continue
        }

        # Idempotence: remove any existing user-scope entry of this name first,
        # so the re-add is clean. Scoped to user, so a project-scope .mcp.json of
        # the same name in the current folder is never the one removed.
        if ($null -ne $existing) {
            if ($e.Kind -eq 'http') {
                Write-Host "Existing $name entry differs from the wanted one; re-adding it deletes its stored sign-in, so sign in again afterwards." -ForegroundColor Yellow
            }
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

        # --- Verify own footprint ---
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
        if ($e.Kind -eq 'http') {
            if (-not (Test-HttpEntry $entry $e)) {
                Write-Host "FOOTPRINT FAIL: $name entry present but not type http, url $($e.Url), oauth.scopes '$($e.Scopes)'." -ForegroundColor Red
                Write-Host "  type: $($entry.type)  url: $($entry.url)  scopes: $($entry.oauth.scopes)" -ForegroundColor Red
                exit 1
            }
            Write-Host "OK: mcpServers.$name present, type http, url $($e.Url), oauth.scopes '$($e.Scopes)'."
            continue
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
    # For your eyes only: the verify above decided success. The nested claude can
    # print hook noise on stderr, which PS 5.1 under 'Stop' turns into a
    # terminating NativeCommandError and a false exit 1. So this one call runs
    # under 'Continue', its stderr shown among its output lines.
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
    if ($Heptabase) {
        Write-Host "Heptabase: heptabase and heptabase-read show 'needs authentication' until signed in. In a session run /mcp, select heptabase and sign in through the browser, then the same for heptabase-read, granting it read access only."
    }
    if ($SignedInBrowser) {
        Write-Host "signed-in-browser: 'connected' above means the server starts, not that it reached a browser. Its first call needs the Chrome on port $SignedInBrowserPort to be running."
    }
}
finally {
    $env:CLAUDE_CONFIG_DIR = $prev
}
# Reached only when every entry verified. Explicit, so a non-zero exit left by
# the informational claude mcp list never reads as a failed wiring.
exit 0
