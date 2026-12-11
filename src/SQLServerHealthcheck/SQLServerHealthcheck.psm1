<#
    SQLServerHealthcheck: health check of Windows servers and SQL Server instances, built on dbatools.

    Private\   helpers of the module
    Public\    exported functions
    Checks\    the catalog of checks, registered with Register-SqlHealthCheck (run in this order)
    Assets\    style sheet embedded in the HTML report
#>
Set-StrictMode -Version 2.0

$script:HcModuleRoot = $PSScriptRoot
$script:HcModuleVersion = (Import-PowerShellDataFile -Path (Join-Path $PSScriptRoot 'SQLServerHealthcheck.psd1')).ModuleVersion

foreach ($folder in 'Private', 'Public') {
    foreach ($file in Get-ChildItem -Path (Join-Path $PSScriptRoot $folder) -Filter *.ps1 | Sort-Object Name) {
        . $file.FullName
    }
}
foreach ($file in 'Windows.ps1', 'SqlServer.ps1', 'AlwaysOn.ps1') {
    . (Join-Path (Join-Path $PSScriptRoot 'Checks') $file)
}
