<#
.SYNOPSIS
    Runs the SQL Server health check described by a configuration file: report files, optional mail,
    retention of old reports and logs. Made for scheduled tasks and SQL Server Agent jobs.

.DESCRIPTION
    1. reads and validates the configuration (config.json next to this script by default);
    2. starts a log file in Log.Directory;
    3. runs the enabled checks against the targets;
    4. writes the reports (Report.Formats: Html, Json) in Report.OutputDirectory;
    5. mails them when Email.Enabled is true or -SendEmail is given;
    6. deletes reports and logs older than their RetentionDays.

    Exit code: 0 when every check ran on every target, 1 when a check failed on a target (the
    report is still written), 2 when the run itself failed (configuration, output folder, mail).

.EXAMPLE
    .\Invoke-HealthCheck.ps1
.EXAMPLE
    .\Invoke-HealthCheck.ps1 -ConfigPath D:\HealthCheck\prod.json -Format Html, Json -SendEmail
.EXAMPLE
    .\Invoke-HealthCheck.ps1 -Check SQLServerServiceState, DatabaseBackupHistory -PassThru
#>
[CmdletBinding()]
param(
    [string] $ConfigPath = (Join-Path $PSScriptRoot 'config.json'),
    [string[]] $Check,
    [string[]] $ExcludeCheck,
    [ValidateSet('Html', 'Json')] [string[]] $Format,
    [string] $OutputDirectory,
    [switch] $SendEmail,
    [pscredential] $Credential,
    [pscredential] $SqlCredential,
    [switch] $PassThru
)

$ErrorActionPreference = 'Stop'
try {
    Import-Module (Join-Path $PSScriptRoot 'src/SQLServerHealthcheck/SQLServerHealthcheck.psd1') -Force
    $config = Import-SqlHealthCheckConfig -Path $ConfigPath
    if ($OutputDirectory) { $config.Report.OutputDirectory = $OutputDirectory }
    if (-not $Format) { $Format = $config.Report.Formats }

    $log = Start-SqlHealthCheckLog -Directory $config.Log.Directory
    $run = Invoke-SqlHealthCheck -Configuration $config -Name $Check -ExcludeName $ExcludeCheck -Credential $Credential -SqlCredential $SqlCredential
    $files = @($run | Export-SqlHealthCheckReport -Path $config.Report.OutputDirectory -Format $Format)

    if ($SendEmail -or $config.Email.Enabled) {
        Send-SqlHealthCheckReport -Configuration $config -Run $run -Attachment $files.FullName
    }
    Remove-SqlHealthCheckOldFile -Path $config.Report.OutputDirectory -Days $config.Report.RetentionDays -Include '*.html', '*.json'
    Remove-SqlHealthCheckOldFile -Path $config.Log.Directory -Days $config.Log.RetentionDays -Include '*.log'

    $failed = @($run.Results | Where-Object { $_.Status -in 'Failed', 'Partial' })
    foreach ($file in $files) { Write-Host "Report: $($file.FullName)" }
    Write-Host "Log:    $log"
    if ($failed) { Write-Warning "Checks with errors: $(($failed | ForEach-Object Name) -join ', ') (see the report)." }
    if ($PassThru) { $run }
    $exitCode = if ($failed) { 1 } else { 0 }
} catch {
    Write-Error -Message "Health check failed: $($_.Exception.Message)" -ErrorAction Continue
    $exitCode = 2
}
exit $exitCode
