# Configuration: defaults, loading from JSON, validation.

function Get-HcDefaultConfiguration {
    <# Settings used when the configuration file leaves them out. #>
    [ordered] @{
        Targets = [ordered] @{ Computers = @(); SqlInstances = @(); Listeners = @() }
        Report  = [ordered] @{
            Title           = 'SQL Server Health Check'
            OutputDirectory = 'Reports'
            Formats         = @('Html')
            DiskSizeUnit    = 'GB'
            RetentionDays   = 30
        }
        Log     = [ordered] @{ Directory = 'Logs'; RetentionDays = 30 }
        Sql     = [ordered] @{ TrustServerCertificate = $true }
        Email   = [ordered] @{
            Enabled        = $false
            SmtpServer     = ''
            Port           = 25
            UseSsl         = $false
            From           = ''
            To             = @()
            Subject        = 'SQL Server Health Check'
            CredentialFile = ''
        }
        Checks  = [ordered] @{}
    }
}

function Merge-HcConfiguration {
    <# Copies the values of $Override onto $Base, section by section (two levels). #>
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Base,
        [Parameter(Mandatory)] [psobject] $Override
    )
    foreach ($section in $Override.PSObject.Properties) {
        if (-not $Base.Contains($section.Name)) {
            throw "Unknown configuration section '$($section.Name)'. Known sections: $($Base.Keys -join ', ')."
        }
        foreach ($setting in $section.Value.PSObject.Properties) {
            if ($section.Name -ne 'Checks' -and -not $Base[$section.Name].Contains($setting.Name)) {
                throw "Unknown setting '$($section.Name).$($setting.Name)'."
            }
            $Base[$section.Name][$setting.Name] = $setting.Value
        }
    }
    $Base
}

function Resolve-HcPath {
    <# Relative paths of the configuration are relative to the folder of the configuration file. #>
    param([string] $Path, [string] $BaseDirectory)
    if (-not $Path) { return $Path }
    if ([System.IO.Path]::IsPathRooted($Path)) { return $Path }
    [System.IO.Path]::GetFullPath((Join-Path $BaseDirectory $Path))
}

function Test-HcConfiguration {
    <# Throws with every problem found in a merged configuration. #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Configuration)
    $problems = [System.Collections.Generic.List[string]]::new()
    $targets = $Configuration.Targets
    if (-not (@($targets.Computers) + @($targets.SqlInstances) + @($targets.Listeners) | Where-Object { $_ })) {
        $problems.Add('Targets: give at least one computer, SQL Server instance or listener.')
    }
    if ($Configuration.Report.DiskSizeUnit -notin 'Bytes', 'KB', 'MB', 'GB', 'TB', 'PB') {
        $problems.Add("Report.DiskSizeUnit: '$($Configuration.Report.DiskSizeUnit)' is not one of Bytes, KB, MB, GB, TB, PB.")
    }
    foreach ($format in @($Configuration.Report.Formats)) {
        if ($format -notin 'Html', 'Json') { $problems.Add("Report.Formats: '$format' is not Html or Json.") }
    }
    foreach ($name in 'Report', 'Log') {
        $days = $Configuration[$name].RetentionDays
        if ($days -isnot [int] -and $days -isnot [long] -or $days -lt 0) { $problems.Add("$name.RetentionDays: a whole number of days, 0 to keep everything.") }
    }
    $email = $Configuration.Email
    if ($email.Enabled) {
        foreach ($setting in 'SmtpServer', 'From') { if (-not $email[$setting]) { $problems.Add("Email.${setting}: required when Email.Enabled is true.") } }
        if (-not @($email.To | Where-Object { $_ })) { $problems.Add('Email.To: required when Email.Enabled is true.') }
    }
    $known = @(Get-SqlHealthCheckDefinition | ForEach-Object Name)
    foreach ($check in $Configuration.Checks.Keys) {
        if ($check -notin $known) { $problems.Add("Checks.${check}: unknown check. Run Get-SqlHealthCheckDefinition for the list.") }
        elseif ($Configuration.Checks[$check] -isnot [bool]) { $problems.Add("Checks.${check}: true or false.") }
    }
    if ($problems.Count) { throw "Invalid configuration:`n - $($problems -join "`n - ")" }
}
