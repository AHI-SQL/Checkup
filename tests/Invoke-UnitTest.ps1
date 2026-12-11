<#
.SYNOPSIS
    Unit tests of the module, without any server: catalog, configuration, execution with test checks,
    HTML and JSON output, retention.

.DESCRIPTION
    Runs on Windows PowerShell 5.1 or PowerShell 7 (Windows or Linux). The real checks are not run:
    test checks registered here stand in for them. Exit code 1 when a test fails.

.EXAMPLE
    pwsh -NoProfile -File .\tests\Invoke-UnitTest.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'src/SQLServerHealthcheck/SQLServerHealthcheck.psd1') -Force
$failures = 0
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("hc-unit-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void] (New-Item -ItemType Directory -Path $work)

function Check([string] $Name, [bool] $Condition, [string] $Detail = '') {
    if ($Condition) { Write-Host "PASS  $Name $Detail" } else { Write-Host "FAIL  $Name $Detail"; $script:failures++ }
}

function Get-Error([scriptblock] $Script) {
    try { & $Script; return '' } catch { return $_.Exception.Message }
}

function Write-Config([string] $Name, [string] $Json) {
    $path = Join-Path $work $Name
    Set-Content -LiteralPath $path -Value $Json -Encoding UTF8
    $path
}

try {
    # --- Catalog ---------------------------------------------------------------------------------
    $catalog = @(Get-SqlHealthCheckDefinition)
    Check 'catalog has the 25 checks' ($catalog.Count -eq 25) "($($catalog.Count))"
    Check 'every check has a title, a category and a target' (-not ($catalog | Where-Object { -not $_.Title -or -not $_.Category -or $_.Target -notin 'Computer', 'SqlInstance', 'Listener' }))
    Check 'catalog keeps the report order' ($catalog[0].Name -eq 'ComputersInformation' -and $catalog[-1].Name -eq 'DatabaseStateInAvailabilityGroup')

    # --- Configuration ---------------------------------------------------------------------------
    $example = Import-SqlHealthCheckConfig -Path (Join-Path $root 'config.example.json')
    Check 'example configuration is valid' ($example.Targets.SqlInstances.Count -eq 2 -and $example.Checks.AvailabilityGroupHealth -eq $false)
    Check 'relative paths resolved from the configuration folder' ($example.Report.OutputDirectory -eq [System.IO.Path]::GetFullPath((Join-Path $root 'Reports')))
    $minimal = Import-SqlHealthCheckConfig -Path (Write-Config 'minimal.json' '{ "Targets": { "SqlInstances": [ "SQL01" ] } }')
    Check 'defaults applied to missing settings' ($minimal.Report.DiskSizeUnit -eq 'GB' -and $minimal.Report.RetentionDays -eq 30 -and -not $minimal.Email.Enabled)

    $cases = @(
        @{ Name = 'unknown setting refused'; Json = '{ "Targets": { "SqlInstances": [ "S" ] }, "Report": { "Titel": "x" } }'; Expect = 'Unknown setting .Report.Titel' }
        @{ Name = 'unknown section refused'; Json = '{ "Targets": { "SqlInstances": [ "S" ] }, "Smtp": {} }'; Expect = "Unknown configuration section 'Smtp'" }
        @{ Name = 'unknown check refused'; Json = '{ "Targets": { "SqlInstances": [ "S" ] }, "Checks": { "Nope": true } }'; Expect = 'Checks.Nope: unknown check' }
        @{ Name = 'non-boolean check switch refused'; Json = '{ "Targets": { "SqlInstances": [ "S" ] }, "Checks": { "LastDBCC": "yes" } }'; Expect = 'Checks.LastDBCC: true or false' }
        @{ Name = 'configuration without target refused'; Json = '{ "Targets": { "Computers": [] } }'; Expect = 'at least one computer' }
        @{ Name = 'invalid disk unit refused'; Json = '{ "Targets": { "SqlInstances": [ "S" ] }, "Report": { "DiskSizeUnit": "GiB" } }'; Expect = 'DiskSizeUnit' }
        @{ Name = 'mail without recipient refused'; Json = '{ "Targets": { "SqlInstances": [ "S" ] }, "Email": { "Enabled": true, "SmtpServer": "smtp", "From": "a@b.c" } }'; Expect = 'Email.To' }
        @{ Name = 'invalid JSON reported'; Json = '{ "Targets": '; Expect = 'not valid JSON' }
    )
    foreach ($case in $cases) {
        $message = Get-Error { Import-SqlHealthCheckConfig -Path (Write-Config 'case.json' $case.Json) }
        Check $case.Name ($message -match [regex]::Escape($case.Expect).Replace('\.', '.')) "($($message -split "`n" | Select-Object -Last 1))"
    }

    # --- Execution with test checks --------------------------------------------------------------
    Register-SqlHealthCheck -Name TestRows -Title 'Test rows' -Category 'Test' -Target Computer `
        -StatusRule @{ State = @{ Running = 'Pass'; Stopped = 'Fail' } } -Collect {
        param($Target, $Context)
        [pscustomobject] @{ ComputerName = $Target; State = 'Running'; When = [datetime] '2026-12-11 08:30:00'; Items = @('a', 'b') }
        [pscustomobject] @{ ComputerName = $Target; State = 'Stopped'; When = $null; Items = @(); Html = '<b>x</b> & "y"' }
    }
    Register-SqlHealthCheck -Name TestPartial -Title 'Test partial' -Category 'Test' -Target Computer -Collect {
        param($Target, $Context)
        if ($Target -eq 'BAD') { throw "cannot reach $Target" }
        [pscustomobject] @{ ComputerName = $Target }
    }
    Register-SqlHealthCheck -Name TestFailed -Title 'Test failed' -Category 'Test' -Target SqlInstance -Collect {
        param($Target, $Context)
        Get-Item -LiteralPath '/no/such/path/at/all'
    }
    Register-SqlHealthCheck -Name TestWarning -Title 'Test warning' -Category 'Test' -Target SqlInstance -Collect {
        param($Target, $Context)
        Write-Warning "something odd on $Target"
        [pscustomobject] @{ SqlInstance = $Target; Value = 1 }
    }
    Register-SqlHealthCheck -Name TestEmpty -Title 'Test empty' -Category 'Test' -Target SqlInstance -Collect { param($Target, $Context) }
    Register-SqlHealthCheck -Name TestListener -Title 'Test listener' -Category 'Test' -Target Listener -Collect { param($Target, $Context) 'never' }
    Register-SqlHealthCheck -Name TestDisabled -Title 'Test disabled' -Category 'Test' -Target SqlInstance -Collect { param($Target, $Context) 'never' }

    $config = New-SqlHealthCheckConfig -ComputerName 'SRV1', 'BAD' -SqlInstance 'SQL1' -Title 'Unit test <run>'
    $config.Checks.TestDisabled = $false
    $tests = 'TestRows', 'TestPartial', 'TestFailed', 'TestWarning', 'TestEmpty', 'TestListener'
    $run = Invoke-SqlHealthCheck -Configuration $config -Name ($tests + 'TestDisabled') -ExcludeName 'TestDisabled'
    $r = @{}; foreach ($x in $run.Results) { $r[$x.Name] = $x }
    Check 'only the selected checks run' (@($run.Results | Where-Object { $_.Status -ne 'Disabled' }).Count -eq 6)
    Check 'rows from every target' ($r.TestRows.Status -eq 'Completed' -and $r.TestRows.Rows.Count -eq 4)
    Check 'columns are the union of the properties, in order' (($r.TestRows.Columns -join ',') -eq 'ComputerName,State,When,Items,Html')
    Check 'values formatted as text' ($r.TestRows.Rows[0].When -eq '2026-12-11 08:30:00' -and $r.TestRows.Rows[0].Items -eq "a`nb" -and $r.TestRows.Rows[1].When -eq '')
    Check 'status rules counted' ($r.TestRows.PassCount -eq 2 -and $r.TestRows.FailCount -eq 2)
    Check 'one failing target makes the check Partial' ($r.TestPartial.Status -eq 'Partial' -and $r.TestPartial.Rows.Count -eq 1 -and $r.TestPartial.Errors[0].Target -eq 'BAD') "($($r.TestPartial.Errors[0].Message))"
    Check 'non-terminating error caught, check Failed' ($r.TestFailed.Status -eq 'Failed' -and $r.TestFailed.Errors.Count -eq 1)
    Check 'warning recorded with its target' ($r.TestWarning.Status -eq 'Completed' -and $r.TestWarning.Warnings[0].Message -eq 'something odd on SQL1' -and $r.TestWarning.Rows.Count -eq 1)
    Check 'empty result is Completed' ($r.TestEmpty.Status -eq 'Completed' -and $r.TestEmpty.Rows.Count -eq 0)
    Check 'check without target is NoTarget' ($r.TestListener.Status -eq 'NoTarget')
    Check 'excluded check is Disabled' ($r.TestDisabled.Status -eq 'Disabled')
    Check 'unknown check name refused' ((Get-Error { Invoke-SqlHealthCheck -Configuration $config -Name 'Nope' }) -match "Unknown check 'Nope'")
    $byConfig = Invoke-SqlHealthCheck -Configuration $config -ExcludeName ($catalog.Name + $tests)
    Check 'disabled in the configuration' (($byConfig.Results | Where-Object Name -eq 'TestDisabled').Status -eq 'Disabled')
    $clean = Invoke-SqlHealthCheck -Configuration $config -Name 'TestRows', 'TestEmpty'
    $cleanHtml = ConvertTo-SqlHealthCheckHtml -Run $clean
    Check 'report of a run without errors' ($cleanHtml -match 'every target answered') 
    $noneHtml = ConvertTo-SqlHealthCheckHtml -Run $byConfig
    Check 'report of a run where nothing ran' ($noneHtml -match '<span class="card-value">0</span>')

    # --- HTML ------------------------------------------------------------------------------------
    $html = ConvertTo-SqlHealthCheckHtml -Run $run
    Check 'HTML is one self-contained page' ($html -match '<style>' -and $html -notmatch '<link ' -and $html -match '--accent')
    $xml = $null
    try { $xml = [xml] ($html -replace '^<!DOCTYPE html>', '') } catch { }
    Check 'HTML is well-formed' ($null -ne $xml)
    Check 'values and title are HTML-encoded' ($html -match '&lt;b&gt;x&lt;/b&gt; &amp; &quot;y&quot;' -and $html -notmatch '<b>x</b>' -and $html -match 'Unit test &lt;run&gt;')
    Check 'one section per check run, with an anchor' (($tests | Where-Object { $_ -ne 'TestListener' } | Where-Object { $html -notmatch "<section class=`"check[^`"]*`" id=`"$_`"" }).Count -eq 0)
    Check 'flagged values shown as pills' ($html -match '<span class="pill pill-fail">Stopped</span>' -and $html -match '<span class="pill pill-pass">Running</span>')
    Check 'errors and warnings shown' ($html -match 'callout-error"><strong>BAD</strong> cannot reach BAD' -and $html -match 'callout-warning')
    Check 'checks not run listed' ($html -match 'Test disabled</strong> <span>disabled in the configuration' -and $html -match 'no listener to check')
    Check 'multi-line values kept' ($html -match '<td>a<br />b</td>')
    Check 'column names split into words' ($html -match '>Computer Name</th>')

    # --- Files -----------------------------------------------------------------------------------
    $files = @($run | Export-SqlHealthCheckReport -Path (Join-Path $work 'Reports') -Format Html, Json)
    Check 'HTML and JSON files written' ($files.Count -eq 2 -and ($files.Name -match "^HealthCheck_$($run.StartTime.ToString('yyyyMMdd_HHmmss'))\.(html|json)$").Count -eq 2)
    $json = Get-Content -LiteralPath ($files | Where-Object Extension -eq '.json').FullName -Raw | ConvertFrom-Json
    $jsonRows = ($json.results | Where-Object name -eq 'TestRows')
    Check 'JSON keeps results, rows and flags' ($json.results.Count -eq $run.Results.Count -and $jsonRows.rows.Count -eq 4 -and $jsonRows.flagged.fail -eq 2 -and $jsonRows.rows[1].Html -eq '<b>x</b> & "y"') "($($json.results.Count) results, $($jsonRows.rows.Count) rows, $($jsonRows.flagged.fail) flagged)"

    $old = Join-Path $work 'Reports/HealthCheck_20200101_000000.html'
    Set-Content -LiteralPath $old -Value 'old'
    (Get-Item -LiteralPath $old).LastWriteTime = (Get-Date).AddDays(-40)
    Set-Content -LiteralPath (Join-Path $work 'Reports/keep.txt') -Value 'other'
    (Get-Item -LiteralPath (Join-Path $work 'Reports/keep.txt')).LastWriteTime = (Get-Date).AddDays(-40)
    Remove-SqlHealthCheckOldFile -Path (Join-Path $work 'Reports') -Days 30 -Include '*.html', '*.json'
    Check 'retention deletes old reports only' (-not (Test-Path $old) -and (Test-Path (Join-Path $work 'Reports/keep.txt')) -and @(Get-ChildItem (Join-Path $work 'Reports') -Filter 'HealthCheck_*').Count -eq 2)

    $log = Start-SqlHealthCheckLog -Directory (Join-Path $work 'Logs')
    [void] (Invoke-SqlHealthCheck -Configuration $config -Name 'TestPartial')
    $logText = Get-Content -LiteralPath $log -Raw
    Check 'log records the run' ($logText -match 'Check TestPartial failed on BAD: cannot reach BAD' -and $logText -match 'Health check finished')
} finally {
    Remove-Module SQLServerHealthcheck -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures) { Write-Host "$failures TEST(S) FAILED"; exit 1 }
Write-Host 'ALL TESTS PASSED'
