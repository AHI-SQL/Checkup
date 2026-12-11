function Invoke-SqlHealthCheck {
    <#
    .SYNOPSIS
        Runs the checks of the catalog against the targets of a configuration.

    .DESCRIPTION
        Each enabled check runs once per target of its kind (Windows computer, SQL Server instance or
        listener). A failing target does not stop the run: its error is recorded in the result of the
        check, which becomes Partial (some targets answered) or Failed (none did). dbatools warnings
        are recorded the same way.

        Returns one run object: Title, StartTime, EndTime, DurationSeconds, RunBy, Targets, Results.
        Each result has Name, Title, Category, Target, Description, Status (Completed, Partial,
        Failed, Disabled, NoTarget), Columns, Rows (strings), Errors, Warnings, DurationSeconds and
        the count of highlighted cells (PassCount, WarnCount, FailCount).
        Pass it to Export-SqlHealthCheckReport or ConvertTo-SqlHealthCheckHtml.

    .PARAMETER Name
        Run only these checks (names from Get-SqlHealthCheckDefinition), even if disabled in the
        configuration.

    .PARAMETER Credential
        Windows credential for the computers; integrated security when left out.

    .PARAMETER SqlCredential
        SQL Server credential for the instances and listeners; integrated security when left out.

    .EXAMPLE
        $run = Invoke-SqlHealthCheck -Configuration (Import-SqlHealthCheckConfig .\config.json)
        $run.Results | Format-Table Name, Status, @{ n = 'Rows'; e = { $_.Rows.Count } }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Configuration,
        [string[]] $Name,
        [string[]] $ExcludeName,
        [pscredential] $Credential,
        [pscredential] $SqlCredential
    )
    $definitions = @(Get-SqlHealthCheckDefinition)
    foreach ($n in @($Name) + @($ExcludeName) | Where-Object { $_ }) {
        if ($n -notin $definitions.Name) { throw "Unknown check '$n'. Run Get-SqlHealthCheckDefinition for the list." }
    }

    $context = Initialize-HcContext -Configuration $Configuration -Credential $Credential -SqlCredential $SqlCredential
    $start = Get-Date
    Write-HcLog "Health check started: $(@($Configuration.Targets.Computers).Count) computer(s), $(@($Configuration.Targets.SqlInstances).Count) instance(s), $(@($Configuration.Targets.Listeners).Count) listener(s)"

    $results = foreach ($definition in $definitions) {
        $enabled = if ($Name) { $definition.Name -in $Name }
                   elseif ($Configuration.Checks.Contains($definition.Name)) { [bool] $Configuration.Checks[$definition.Name] }
                   else { $definition.EnabledByDefault }
        if ($ExcludeName -and $definition.Name -in $ExcludeName) { $enabled = $false }
        Invoke-HcCheck -Definition $definition -Context $context -Enabled $enabled
    }

    $end = Get-Date
    Write-HcLog ('Health check finished in {0:N1} s' -f ($end - $start).TotalSeconds)
    [pscustomobject] @{
        PSTypeName      = 'SqlHealthCheck.Run'
        Title           = $Configuration.Report.Title
        StartTime       = $start
        EndTime         = $end
        DurationSeconds = [math]::Round(($end - $start).TotalSeconds, 1)
        RunBy           = '{0} on {1}' -f [Environment]::UserName, [Environment]::MachineName
        Targets         = [pscustomobject] @{
            Computers    = @($Configuration.Targets.Computers)
            SqlInstances = @($Configuration.Targets.SqlInstances)
            Listeners    = @($Configuration.Targets.Listeners)
        }
        Results         = @($results)
    }
}
