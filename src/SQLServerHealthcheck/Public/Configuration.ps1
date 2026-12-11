function Import-SqlHealthCheckConfig {
    <#
    .SYNOPSIS
        Reads a configuration file (JSON), applies the defaults and validates it.

    .DESCRIPTION
        Returns an ordered dictionary with the sections Targets, Report, Log, Sql, Email and Checks.
        Settings left out take their default value; unknown settings are refused, so that a typo
        does not go unnoticed. Relative paths (Report.OutputDirectory, Log.Directory,
        Email.CredentialFile) are made relative to the folder of the configuration file.
        See config.example.json.

    .EXAMPLE
        $config = Import-SqlHealthCheckConfig -Path .\config.json
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Configuration file not found: $Path" }
    $file = Get-Item -LiteralPath $Path
    try { $json = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch { throw "Configuration file $($file.FullName) is not valid JSON: $($_.Exception.Message)" }

    $configuration = Merge-HcConfiguration -Base (Get-HcDefaultConfiguration) -Override $json
    $baseDirectory = $file.DirectoryName
    $configuration.Report.OutputDirectory = Resolve-HcPath $configuration.Report.OutputDirectory $baseDirectory
    $configuration.Log.Directory = Resolve-HcPath $configuration.Log.Directory $baseDirectory
    $configuration.Email.CredentialFile = Resolve-HcPath $configuration.Email.CredentialFile $baseDirectory
    foreach ($kind in 'Computers', 'SqlInstances', 'Listeners') {
        $configuration.Targets[$kind] = @($configuration.Targets[$kind] | Where-Object { $_ })
    }
    $configuration.Email.To = @($configuration.Email.To | Where-Object { $_ })
    $configuration.Report.Formats = @($configuration.Report.Formats)
    Test-HcConfiguration -Configuration $configuration
    $configuration
}

function New-SqlHealthCheckConfig {
    <#
    .SYNOPSIS
        Builds a configuration in memory, without a file: for scripts and scheduled tasks.
    .EXAMPLE
        $config = New-SqlHealthCheckConfig -SqlInstance SQL01, SQL02 -ComputerName SQL01, SQL02
        Invoke-SqlHealthCheck -Configuration $config | Export-SqlHealthCheckReport -Path C:\Reports
    #>
    [CmdletBinding()]
    param(
        [string[]] $ComputerName = @(),
        [string[]] $SqlInstance = @(),
        [string[]] $Listener = @(),
        [string] $Title,
        [ValidateSet('Bytes', 'KB', 'MB', 'GB', 'TB', 'PB')] [string] $DiskSizeUnit = 'GB'
    )
    $configuration = Get-HcDefaultConfiguration
    $configuration.Targets.Computers = @($ComputerName)
    $configuration.Targets.SqlInstances = @($SqlInstance)
    $configuration.Targets.Listeners = @($Listener)
    $configuration.Report.DiskSizeUnit = $DiskSizeUnit
    if ($Title) { $configuration.Report.Title = $Title }
    Test-HcConfiguration -Configuration $configuration
    $configuration
}
