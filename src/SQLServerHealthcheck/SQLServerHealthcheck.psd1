@{
    RootModule        = 'SQLServerHealthcheck.psm1'
    ModuleVersion     = '2.0.0'
    GUID              = '5d0f7f0e-6a51-4c47-9f1b-2f7c3b9e4a21'
    Author            = 'AHI-SQL'
    Description       = 'Health check of Windows servers and SQL Server instances, built on dbatools, with an HTML report.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Invoke-SqlHealthCheck'
        'Get-SqlHealthCheckDefinition'
        'Register-SqlHealthCheck'
        'Import-SqlHealthCheckConfig'
        'New-SqlHealthCheckConfig'
        'ConvertTo-SqlHealthCheckHtml'
        'Export-SqlHealthCheckReport'
        'Send-SqlHealthCheckReport'
        'New-SqlHealthCheckCredential'
        'Remove-SqlHealthCheckOldFile'
        'Start-SqlHealthCheckLog'
        'Format-SqlServerVolume'
        'Disable-VolumeIndexing'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{ PSData = @{ Tags = @('SQLServer', 'dbatools', 'HealthCheck', 'Report'); ExternalModuleDependencies = @('dbatools') } }
}
