# Checks of the SQL Server instances (target: SqlInstance).

$script:HcSystemDatabases = 'master', 'model', 'msdb', 'tempdb'

Register-SqlHealthCheck -Name SQLTraceFlag -Title 'Trace flags' -Category 'SQL Server' -Target SqlInstance `
    -Description 'Global trace flags enabled on the instance.' -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaTraceFlag -SqlInstance $Target @sql | Select-Object ComputerName, SqlInstance, TraceFlag, Status
}

Register-SqlHealthCheck -Name SQLInstanceProperty -Title 'Version and edition' -Category 'SQL Server' -Target SqlInstance -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaInstanceProperty -SqlInstance $Target -InstanceProperty VersionString, Edition @sql |
        Select-Object ComputerName, SqlInstance, Name, Value
}

Register-SqlHealthCheck -Name SQLInstanceBuild -Title 'Build level' -Category 'SQL Server' -Target SqlInstance `
    -Description 'Build of the instance compared with the latest cumulative update known to dbatools.' `
    -StatusRule @{ Compliant = @{ True = 'Pass'; False = 'Fail' } } -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Test-DbaBuild -SqlInstance $Target -Latest @sql | Select-Object SqlInstance, BuildLevel, BuildTarget, Compliant
}

Register-SqlHealthCheck -Name SQLDatabaseEngineProperty -Title 'Engine configuration' -Category 'SQL Server' -Target SqlInstance `
    -Description 'Server options usually reviewed in a health check (sys.configurations, value in use).' -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    $query = "SELECT @@SERVERNAME AS ServerName, name AS PropertyName, value_in_use AS PropertyValue
              FROM sys.configurations
              WHERE name IN (N'backup compression default', N'backup checksum default', N'fill factor (%)',
                             N'optimize for ad hoc workloads', N'min server memory (MB)', N'max server memory (MB)',
                             N'remote admin connections', N'cost threshold for parallelism', N'max degree of parallelism')
              ORDER BY name;"
    Invoke-DbaQuery -SqlInstance $Target -Query $query -As PSObject @sql
}

Register-SqlHealthCheck -Name SQLInstanceOperator -Title 'Agent operators' -Category 'SQL Server Agent' -Target SqlInstance -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaAgentOperator -SqlInstance $Target @sql | Select-Object ComputerName, SqlInstance, Name, IsEnabled, EmailAddress
}

Register-SqlHealthCheck -Name SQLAgentAlert -Title 'Agent alerts' -Category 'SQL Server Agent' -Target SqlInstance -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaAgentAlert -SqlInstance $Target @sql | Select-Object ComputerName, SqlInstance, Name, IsEnabled, AlertType
}

Register-SqlHealthCheck -Name AgentJobHistory -Title 'Failed Agent jobs' -Category 'SQL Server Agent' -Target SqlInstance `
    -Description 'Latest failed run of each job in the Agent history.' -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaAgentJobHistory -SqlInstance $Target -ExcludeJobSteps @sql |
        Where-Object { $_.Status -ne 'Succeeded' } |
        Group-Object Job |
        ForEach-Object { $_.Group | Sort-Object RunDate -Descending | Select-Object -First 1 } |
        Select-Object ComputerName, InstanceName, Job, RunDate, EndDate, Status, Message
}

Register-SqlHealthCheck -Name SQLDbState -Title 'Database state' -Category 'Databases' -Target SqlInstance `
    -StatusRule @{ Status = @{ ONLINE = 'Pass'; OFFLINE = 'Fail'; SUSPECT = 'Fail'; EMERGENCY = 'Fail' } } -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaDbState -SqlInstance $Target @sql | Select-Object ComputerName, SqlInstance, DatabaseName, RW, Status
}

Register-SqlHealthCheck -Name SQLDatabaseGeneralInformation -Title 'Database options' -Category 'Databases' -Target SqlInstance -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaDatabase -SqlInstance $Target @sql |
        Select-Object ComputerName, SqlInstance, Name, Owner, CompatibilityLevel, Collation, RecoveryModel, PageVerify,
            AutoClose, AutoShrink, AutoCreateStatisticsEnabled, AutoUpdateStatisticsEnabled
}

Register-SqlHealthCheck -Name SQLDatabaseQueryStore -Title 'Query Store' -Category 'Databases' -Target SqlInstance `
    -Description 'Actual state of the Query Store of the user databases.' -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Test-DbaDbQueryStore -SqlInstance $Target @sql |
        Where-Object { $_.Name -eq 'ActualState' -and $_.Database -notin $script:HcSystemDatabases } |
        Select-Object ComputerName, SqlInstance, Database, Value
}

Register-SqlHealthCheck -Name DatabaseFileInformation -Title 'Database files' -Category 'Databases' -Target SqlInstance -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaDbFile -SqlInstance $Target @sql |
        Select-Object ComputerName, SqlInstance, Database, LogicalName, PhysicalName, State, MaxSize, Growth,
            NextGrowthEventSize, Size, UsedSpace
}

Register-SqlHealthCheck -Name DatabaseBackupHistory -Title 'Last backups' -Category 'Databases' -Target SqlInstance `
    -Description 'Latest backup of each type, for each database.' -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaDbBackupHistory -SqlInstance $Target -Last @sql | Select-Object SqlInstance, Database, Start, End, Duration, Type
}

Register-SqlHealthCheck -Name TempDBConfig -Title 'TempDB configuration' -Category 'Databases' -Target SqlInstance `
    -Description 'TempDB compared with the best practices tested by dbatools.' -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Test-DbaTempDbConfig -SqlInstance $Target @sql | Select-Object SqlInstance, Rule, Recommended, CurrentSetting, IsBestPractice, Notes
} -StatusRule @{ IsBestPractice = @{ True = 'Pass'; False = 'Fail' } }

Register-SqlHealthCheck -Name LastDBCC -Title 'Last DBCC CHECKDB' -Category 'Databases' -Target SqlInstance `
    -Description 'Date of the last successful DBCC CHECKDB of each database.' -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    Get-DbaLastGoodCheckDb -SqlInstance $Target @sql |
        Where-Object { $_.Database -ne 'tempdb' } |
        Select-Object SqlInstance, Database, @{ n = 'LastGoodCheckDb'; e = { if ($_.LastGoodCheckDb) { $_.LastGoodCheckDb } else { 'Never' } } }, Status
}
