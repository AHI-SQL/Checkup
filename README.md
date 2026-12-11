# Checkup

Health check of Windows servers and SQL Server instances, built on [dbatools](https://dbatools.io). One command collects the configuration and state of every server and instance, and writes a self-contained HTML report (and JSON, for other tools); it can mail the report and runs unattended from a scheduled task or a SQL Server Agent job.

A sample report, from a lab run with anonymized names: [docs/sample-report.html](docs/sample-report.html) (download it and open it in a browser).

## Contents

- [Quick start](#quick-start)
- [What is checked](#what-is-checked)
- [Configuration](#configuration)
- [Running it unattended](#running-it-unattended)
- [Using the module](#using-the-module)
- [Adding a check](#adding-a-check)
- [Report](#report)
- [Repository layout](#repository-layout)
- [Tests](#tests)
- [Changes in version 2](#changes-in-version-2)

## Quick start

Requirements: Windows PowerShell 5.1 or PowerShell 7, and dbatools (`Install-Module dbatools -Scope CurrentUser`). The account that runs the check needs:
- on the Windows servers: administrator rights, WinRM (PowerShell remoting) and CIM access;
- on the SQL Server instances: `sysadmin`, or at least `VIEW SERVER STATE`, `VIEW ANY DEFINITION` and read access to `msdb`.

```powershell
Copy-Item config.example.json config.json    # then list your servers in config.json
.\Invoke-HealthCheck.ps1
```

The report is written to `Reports\HealthCheck_<yyyyMMdd_HHmmss>.html`, and the log to `Logs\`.

```powershell
.\Invoke-HealthCheck.ps1 -Format Html, Json -SendEmail                  # both formats, mailed
.\Invoke-HealthCheck.ps1 -Check SQLServerServiceState, DatabaseBackupHistory
.\Invoke-HealthCheck.ps1 -ExcludeCheck AgentJobHistory
.\Invoke-HealthCheck.ps1 -ConfigPath D:\HealthCheck\prod.json -OutputDirectory \\server\share\reports
.\Invoke-HealthCheck.ps1 -Credential (Get-Credential) -SqlCredential (Get-Credential)
```

Without `-Credential` and `-SqlCredential`, the current Windows account is used everywhere (integrated security).

## What is checked

25 checks, run in this order. Each one is a section of the report; disable any of them in the configuration.

| Category | Check (name in the configuration) | Content |
|---|---|---|
| Windows | `ComputersInformation` | domain, processors, memory |
| | `IndexingEnabled` | Windows Search indexing of the volumes |
| | `NamingDisabled` | creation of 8.3 file names |
| | `LastAccessTime` | updates of the last access time |
| | `OperatingSystem` | version, active power plan (flagged unless High performance) |
| | `SQLSystemConfiguration` | instant file initialization and lock pages in memory of the engine accounts |
| | `OSDiskSpace` | capacity, free space, allocation unit size |
| | `SQLServerServiceState` | SQL Server services (flagged when stopped) |
| SQL Server | `SQLTraceFlag` | global trace flags |
| | `SQLInstanceProperty` | version and edition |
| | `SQLInstanceBuild` | build compared with the latest cumulative update |
| | `SQLDatabaseEngineProperty` | memory, parallelism, backup defaults and other server options |
| SQL Server Agent | `SQLInstanceOperator`, `SQLAgentAlert` | operators and alerts |
| | `AgentJobHistory` | latest failed run of each job |
| Databases | `SQLDbState`, `SQLDatabaseGeneralInformation` | state and options of each database |
| | `SQLDatabaseQueryStore` | Query Store state |
| | `DatabaseFileInformation` | files, sizes, growth |
| | `DatabaseBackupHistory` | latest backup of each type |
| | `TempDBConfig` | TempDB against best practices |
| | `LastDBCC` | last successful DBCC CHECKDB |
| Always On | `ListenerState` | state of the listeners |
| | `AvailabilityGroupHealth`, `DatabaseStateInAvailabilityGroup` | replicas and databases of the availability groups |

`Get-SqlHealthCheckDefinition` lists them with their target type and description.

## Configuration

`config.json`, in JSON. Only `Targets` is required; every other setting has a default. Unknown settings are refused, so a typo does not go unnoticed. Relative paths are relative to the folder of the configuration file.

```json
{
    "Targets": {
        "Computers": [ "SQL01", "SQL02" ],
        "SqlInstances": [ "SQL01", "SQL02\\INST1" ],
        "Listeners": [ "AG1-LISTENER.contoso.local" ]
    },
    "Report": { "Title": "SQL Server Health Check", "OutputDirectory": "Reports", "Formats": [ "Html" ], "DiskSizeUnit": "GB", "RetentionDays": 30 },
    "Log": { "Directory": "Logs", "RetentionDays": 30 },
    "Sql": { "TrustServerCertificate": true },
    "Email": { "Enabled": false, "SmtpServer": "smtp.contoso.local", "Port": 25, "UseSsl": false, "From": "healthcheck@contoso.local", "To": [ "dba-team@contoso.local" ], "Subject": "SQL Server Health Check", "CredentialFile": "" },
    "Checks": { "AvailabilityGroupHealth": false, "DatabaseStateInAvailabilityGroup": false }
}
```

| Setting | Default | Meaning |
|---|---|---|
| `Targets.Computers` | | Windows servers for the Windows checks |
| `Targets.SqlInstances` | | SQL Server instances (`SERVER` or `SERVER\INSTANCE`) |
| `Targets.Listeners` | | availability group listeners |
| `Report.Title` | SQL Server Health Check | title of the report and of the mail |
| `Report.OutputDirectory` | Reports | folder of the reports |
| `Report.Formats` | Html | `Html`, `Json` or both |
| `Report.DiskSizeUnit` | GB | Bytes, KB, MB, GB, TB or PB |
| `Report.RetentionDays` | 30 | reports older than this are deleted after each run; 0 keeps everything |
| `Log.Directory`, `Log.RetentionDays` | Logs, 30 | same for the logs |
| `Sql.TrustServerCertificate` | true | accept self-signed SQL Server certificates (dbatools validates them by default). Set it to false where the instances have trusted certificates |
| `Email.*` | disabled | mail of the report: see below |
| `Checks.<name>` | true | false to skip a check |

**Mail.** With `Email.Enabled` true (or `-SendEmail`), the report files are mailed with a short summary. For an SMTP server that needs authentication, store the credential once, as the account that runs the check, then set `Email.CredentialFile`:

```powershell
New-SqlHealthCheckCredential -Path .\smtp.cred.xml -Credential (Get-Credential)
```

The file is encrypted with Windows DPAPI: only this account, on this machine, can read it. It is ignored by Git (`*.cred.xml`).

## Running it unattended

`Invoke-HealthCheck.ps1` returns an exit code that schedulers understand:

| Code | Meaning |
|---|---|
| 0 | every check ran on every target |
| 1 | a check failed on a target (unreachable server, missing right): the report is written and shows the error |
| 2 | the run failed: invalid configuration, output folder not writable, mail not sent |

Scheduled task, every day at 7:00, as a service account:

```powershell
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -WorkingDirectory 'D:\HealthCheck' `
    -Argument '-NoProfile -ExecutionPolicy Bypass -File D:\HealthCheck\Invoke-HealthCheck.ps1'
Register-ScheduledTask -TaskName 'SQL Server Health Check' -Action $action `
    -Trigger (New-ScheduledTaskTrigger -Daily -At 7am) -User 'CONTOSO\svc_healthcheck' -Password '...'
```

SQL Server Agent job step of type PowerShell or Operating system (CmdExec):

```cmd
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "D:\HealthCheck\Invoke-HealthCheck.ps1"
```

Run it from a machine that reaches every server directly, under an account with the rights above. A PowerShell remoting session cannot be used as a relay: Windows does not pass its credentials on to a second server (the "double hop").

## Using the module

`Invoke-HealthCheck.ps1` is a thin script around the module `src\SQLServerHealthcheck`, which can be used on its own:

```powershell
Import-Module .\src\SQLServerHealthcheck\SQLServerHealthcheck.psd1

$config = New-SqlHealthCheckConfig -ComputerName SQL01, SQL02 -SqlInstance SQL01, SQL02
$run = Invoke-SqlHealthCheck -Configuration $config -Name SQLDbState, DatabaseBackupHistory
$run.Results | Format-Table Name, Status, FailCount, @{ n = 'Rows'; e = { $_.Rows.Count } }
$run | Export-SqlHealthCheckReport -Path C:\Reports -Format Html, Json
```

| Function | Role |
|---|---|
| `Import-SqlHealthCheckConfig`, `New-SqlHealthCheckConfig` | configuration from a file or from parameters |
| `Invoke-SqlHealthCheck` | runs the checks; returns the results |
| `Get-SqlHealthCheckDefinition`, `Register-SqlHealthCheck` | the catalog of checks |
| `ConvertTo-SqlHealthCheckHtml`, `Export-SqlHealthCheckReport` | HTML and JSON output |
| `Send-SqlHealthCheckReport`, `New-SqlHealthCheckCredential` | mail |
| `Start-SqlHealthCheckLog`, `Remove-SqlHealthCheckOldFile` | log file, retention |
| `Format-SqlServerVolume`, `Disable-VolumeIndexing` | volume preparation for SQL Server (not part of the check) |

Every function has its help: `Get-Help Invoke-SqlHealthCheck -Full`.

A failing target never stops the run: its error is recorded in the result of the check, which becomes `Partial` (some targets answered) or `Failed` (none did). Each result also has its rows, its warnings, its duration and the count of flagged values.

## Adding a check

A check is a definition in the catalog: a script block run once per target, returning objects; each object becomes a row. Add it to a file of `src\SQLServerHealthcheck\Checks\`, or register it from your own script after importing the module:

```powershell
Register-SqlHealthCheck -Name OrphanedUsers -Title 'Orphaned users' -Category 'Databases' -Target SqlInstance `
    -Description 'Database users without a login.' -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters          # connection parameters of the run, to splat
    Get-DbaDbOrphanUser -SqlInstance $Target @sql | Select-Object SqlInstance, DatabaseName, User
}
```

`-Target` is `Computer`, `SqlInstance` or `Listener`. `-StatusRule` colours values in the report, for example `@{ State = @{ Running = 'Pass'; Stopped = 'Fail' } }`; a rule can also be a script block that receives the value and returns `Pass`, `Warn`, `Fail` or nothing. The check can then be enabled or disabled in `Checks` of the configuration like the others.

## Report

One HTML page with its style sheet embedded (`src\SQLServerHealthcheck\Assets\report.css`): it can be mailed or archived as it is.

- **Summary**: checks run, rows collected, values flagged, checks with errors, and the servers checked.
- **Navigation** by category, with a coloured dot per check: green (as expected), red (values flagged), amber (some targets failed or warnings), purple (every target failed), grey (no rows).
- **Sections**: one per check, with its description, row count, duration, errors and warnings; flagged values appear as coloured labels.
- **Print**: the navigation is hidden and sections are kept on one page where possible.

The JSON file holds the same results, values as text, for dashboards or comparisons between runs.

## Repository layout

```text
Invoke-HealthCheck.ps1             Entry point: configuration, checks, reports, mail, retention, exit code
config.example.json                Example configuration (copy to config.json, which Git ignores)
src/SQLServerHealthcheck/
    SQLServerHealthcheck.psd1/.psm1  Module manifest and loader
    Public/                        Exported functions
    Private/                       Configuration, execution, formatting, HTML, remote access, logging
    Checks/                        The catalog: Windows.ps1, SqlServer.ps1, AlwaysOn.ps1
    Assets/report.css              Style sheet of the report
tests/
    Invoke-UnitTest.ps1            Unit tests, no server needed
docs/sample-report.html            Sample report
```

## Tests

`tests\Invoke-UnitTest.ps1` (42 tests, no server needed) covers the catalog, the configuration and its validation, the execution with test checks (partial and failed targets, non-terminating errors, warnings, disabled checks), the HTML (well-formed, values encoded, sections, flags) and JSON output, the retention and the log. It runs on Windows PowerShell 5.1 and PowerShell 7, on Windows and Linux:

```powershell
powershell -NoProfile -File .\tests\Invoke-UnitTest.ps1
```

Last run, 2026-12-11: all tests passed on Windows PowerShell 5.1 (Windows Server 2022) and PowerShell 7.7 (Ubuntu 24.04). The whole check then ran as a scheduled task on Windows Server 2022 with dbatools 2.8, against three Windows Server 2022 and 2025 servers and a SQL Server 2022 instance: 22 checks completed, exit code 0, in about one minute. A second run with an instance the machine could not reach (firewall) checked the error handling: each SQL Server check became `Partial` with the error in its section, and the run ended with exit code 1.

## Changes in version 2

The checks are the same as in version 1; the code around them was rewritten.

- **A PowerShell module** instead of scripts sourcing each other: the checks are definitions in a catalog, run by one engine; each check is a few lines.
- **One entry point**, `Invoke-HealthCheck.ps1`, with parameters for automation and an exit code. `main.ps1`, `run_checks.ps1`, `checks.ps1` and `controls_library.ps1` are gone; the XML and XSL output is replaced by JSON.
- **Structured configuration** with defaults and validation, instead of a list of name/value pairs; all checks can be disabled, including the 8.3 names and last access time checks, which had no switch.
- **Error handling per target**: one unreachable server no longer stops the run or empties a section silently.
- **New report**: self-contained page (the old one linked `..\style.css`, missing once mailed), summary, navigation, sections as cards, HTML-encoded values, status rules declared with each check instead of text replacements in the HTML.
- **Credentials**: optional Windows and SQL Server credentials; the SMTP password is stored with `Export-Clixml` (DPAPI) instead of a secure string file and a separate user name setting.
- **Fixes**: the failed Agent jobs check now shows the latest failure of each job (it showed one failure per instance); the engine configuration shows the values in use; `Disable-VolumeIndexing` now finds the volume (the drive letter filter lacked the colon); retention now uses the date of last change of the files.
