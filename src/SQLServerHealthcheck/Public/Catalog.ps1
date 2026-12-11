# The catalog of checks: every check is a definition registered with Register-SqlHealthCheck.

$script:HcChecks = [ordered] @{}

function Register-SqlHealthCheck {
    <#
    .SYNOPSIS
        Adds a check to the catalog, or replaces the check of the same name.

    .DESCRIPTION
        A check collects data from each target of one kind and returns objects; each object becomes a
        row of its section in the report. The checks of the module are registered in Checks\*.ps1;
        register your own the same way, after importing the module.

    .PARAMETER Target
        Kind of target the check runs against: Computer (Windows servers), SqlInstance or Listener.

    .PARAMETER Collect
        Script block run once per target, with two arguments: the target name and the context of
        the run. The context gives the settings and the connection parameters to splat (copy them
        to a variable first: PowerShell splats variables only):
            $Context.WindowsParameters   @{ Credential = ... } for dbatools commands on Windows
            $Context.SqlParameters       @{ SqlCredential = ... } for dbatools commands on SQL Server
            $Context.Credential          the Windows credential, or $null (integrated security)
            $Context.Configuration       the whole configuration

    .PARAMETER StatusRule
        Optional highlighting of cells: column name -> hashtable (value -> Pass, Warn or Fail) or
        script block (value -> Pass, Warn, Fail or $null). Only highlights values: a check never fails.

    .EXAMPLE
        Register-SqlHealthCheck -Name DatabaseCount -Title 'Database count' -Category 'SQL Server' -Target SqlInstance -Collect {
            param($Target, $Context)
            $sql = $Context.SqlParameters
            Invoke-DbaQuery -SqlInstance $Target @sql -Query 'SELECT COUNT(*) AS Databases FROM sys.databases;'
        }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[A-Za-z][A-Za-z0-9]*$')] [string] $Name,
        [Parameter(Mandatory)] [string] $Title,
        [Parameter(Mandatory)] [string] $Category,
        [Parameter(Mandatory)] [ValidateSet('Computer', 'SqlInstance', 'Listener')] [string] $Target,
        [Parameter(Mandatory)] [scriptblock] $Collect,
        [string] $Description = '',
        [System.Collections.IDictionary] $StatusRule = @{},
        [bool] $EnabledByDefault = $true
    )
    $script:HcChecks[$Name] = [pscustomobject] @{
        PSTypeName       = 'SqlHealthCheck.Definition'
        Name             = $Name
        Title            = $Title
        Category         = $Category
        Target           = $Target
        Description      = $Description
        Collect          = $Collect
        StatusRule       = $StatusRule
        EnabledByDefault = $EnabledByDefault
    }
}

function Get-SqlHealthCheckDefinition {
    <#
    .SYNOPSIS
        Lists the checks of the catalog, in report order.
    .EXAMPLE
        Get-SqlHealthCheckDefinition | Format-Table Name, Category, Target, Title
    #>
    [CmdletBinding()]
    param([string[]] $Name)
    foreach ($check in $script:HcChecks.Values) {
        if (-not $Name -or $check.Name -in $Name) { $check }
    }
}
