# Execution of the checks: context of a run, one check against its targets.

function Initialize-HcContext {
    <# Context handed to every check: settings and connection parameters. #>
    param($Configuration, [pscredential] $Credential, [pscredential] $SqlCredential)
    # The checks of the module use dbatools; a check whose commands are missing fails on its own.
    if (-not (Get-Module dbatools)) {
        if (Get-Module -ListAvailable dbatools) { Import-Module dbatools -ErrorAction Stop -Verbose:$false }
        else {
            Write-Warning 'dbatools is not installed (Install-Module dbatools -Scope CurrentUser): its checks will fail.'
            Write-HcLog 'dbatools is not installed' -Level WARN
        }
    }
    if ($Configuration.Sql.TrustServerCertificate -and (Get-Command Set-DbatoolsInsecureConnection -ErrorAction SilentlyContinue)) {
        # Accept self-signed certificates for this session only (dbatools 2 validates them by default).
        Set-DbatoolsInsecureConnection -SessionOnly -WarningAction SilentlyContinue | Out-Null
    }
    $windows = @{ EnableException = $true }
    $sql = @{ EnableException = $true }
    if ($Credential) { $windows.Credential = $Credential }
    if ($SqlCredential) { $sql.SqlCredential = $SqlCredential }
    [pscustomobject] @{
        Configuration     = $Configuration
        Credential        = $Credential
        SqlCredential     = $SqlCredential
        WindowsParameters = $windows
        SqlParameters     = $sql
    }
}

function Invoke-HcCheck {
    <# Runs one check against each of its targets and builds its result. #>
    param($Definition, $Context, [bool] $Enabled)
    $kind = @{ Computer = 'Computers'; SqlInstance = 'SqlInstances'; Listener = 'Listeners' }[$Definition.Target]
    $targets = @($Context.Configuration.Targets[$kind] | Where-Object { $_ })
    $objects = [System.Collections.Generic.List[object]]::new()
    $errors = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[object]]::new()
    $watch = [System.Diagnostics.Stopwatch]::StartNew()

    if (-not $Enabled) { $status = 'Disabled' }
    elseif (-not $targets) { $status = 'NoTarget' }
    else {
        Write-HcLog "Check $($Definition.Name) on $($targets.Count) target(s)"
        $failedTargets = 0
        foreach ($target in $targets) {
            try {
                # Errors and warnings come back with the output (streams 2 and 3), to be recorded
                # with their target: a check registered outside the module may not stop on errors.
                $output = & {
                    $ErrorActionPreference = 'Stop'
                    & $Definition.Collect $target $Context
                } 2>&1 3>&1
                $targetErrors = 0
                foreach ($item in $output) {
                    if ($item -is [System.Management.Automation.WarningRecord]) {
                        $warnings.Add([pscustomobject] @{ Target = $target; Message = $item.Message })
                    } elseif ($item -is [System.Management.Automation.ErrorRecord]) {
                        $targetErrors++
                        $errors.Add([pscustomobject] @{ Target = $target; Message = ($item.Exception.Message -replace '\s+', ' ') })
                        Write-HcLog "Check $($Definition.Name) error on ${target}: $($item.Exception.Message)" -Level ERROR
                    } elseif ($null -ne $item) { $objects.Add($item) }
                }
                if ($targetErrors) { $failedTargets++ }
            } catch {
                $message = $_.Exception.Message -replace '\s+', ' '
                $errors.Add([pscustomobject] @{ Target = $target; Message = $message })
                $failedTargets++
                Write-HcLog "Check $($Definition.Name) failed on ${target}: $message" -Level ERROR
            }
        }
        $status = if (-not $failedTargets) { 'Completed' } elseif ($failedTargets -lt $targets.Count) { 'Partial' } else { 'Failed' }
    }
    $watch.Stop()

    $table = ConvertTo-HcRow -InputObject $objects
    $counts = @{ Pass = 0; Warn = 0; Fail = 0 }
    foreach ($row in $table.Rows) {
        foreach ($column in $table.Columns) {
            $cell = Get-HcCellStatus -Rules $Definition.StatusRule -Column $column -Value $row[$column]
            if ($cell) { $counts[$cell]++ }
        }
    }
    if ($status -notin 'Disabled', 'NoTarget') {
        Write-HcLog ('Check {0}: {1}, {2} row(s), {3:N1} s' -f $Definition.Name, $status, $table.Rows.Count, $watch.Elapsed.TotalSeconds)
    }
    [pscustomobject] @{
        PSTypeName      = 'SqlHealthCheck.Result'
        Name            = $Definition.Name
        Title           = $Definition.Title
        Category        = $Definition.Category
        Target          = $Definition.Target
        Description     = $Definition.Description
        Status          = $status
        Columns         = $table.Columns
        Rows            = $table.Rows
        Errors          = @($errors)
        Warnings        = @($warnings)
        DurationSeconds = [math]::Round($watch.Elapsed.TotalSeconds, 2)
        PassCount       = $counts.Pass
        WarnCount       = $counts.Warn
        FailCount       = $counts.Fail
        StatusRule      = $Definition.StatusRule
    }
}
