# Checks of Always On availability groups (targets: Listener and SqlInstance).

Register-SqlHealthCheck -Name ListenerState -Title 'Listener state' -Category 'Always On' -Target Listener `
    -Description 'State of the TSQL endpoint the listener connects to (sys.dm_tcp_listener_states).' `
    -StatusRule @{ StateDesc = @{ ONLINE = 'Pass'; OFFLINE = 'Fail' } } -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    $query = "SELECT @@SERVERNAME AS ConnectedTo, ip_address AS IpAddress, port AS Port, state_desc AS StateDesc
              FROM sys.dm_tcp_listener_states
              WHERE is_ipv4 = 1 AND type_desc = 'TSQL' AND ip_address NOT IN ('127.0.0.1', '::', '0.0.0.0');"
    Invoke-DbaQuery -SqlInstance $Target -Query $query -As PSObject @sql |
        Select-Object @{ n = 'Listener'; e = { $Target } }, ConnectedTo, IpAddress, Port, StateDesc
}

Register-SqlHealthCheck -Name AvailabilityGroupHealth -Title 'Availability group replicas' -Category 'Always On' -Target SqlInstance `
    -StatusRule @{ SynchronizationHealthDesc = @{ HEALTHY = 'Pass'; PARTIALLY_HEALTHY = 'Warn'; NOT_HEALTHY = 'Fail' } } -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    $query = "SELECT ag.name AS AvailabilityGroup, rcs.replica_server_name AS ReplicaServerName, rs.role_desc AS RoleDesc,
                     rcs.join_state_desc AS JoinStateDesc, ar.availability_mode_desc AS AvailabilityModeDesc,
                     ar.failover_mode_desc AS FailoverModeDesc, ar.seeding_mode_desc AS SeedingModeDesc,
                     rs.synchronization_health_desc AS SynchronizationHealthDesc
              FROM sys.dm_hadr_availability_replica_cluster_states AS rcs
              JOIN sys.dm_hadr_availability_replica_states AS rs ON rs.replica_id = rcs.replica_id
              JOIN sys.availability_replicas AS ar ON ar.replica_id = rcs.replica_id
              JOIN sys.availability_groups AS ag ON ag.group_id = ar.group_id
              ORDER BY ag.name, rcs.replica_server_name;"
    Invoke-DbaQuery -SqlInstance $Target -Query $query -As PSObject @sql |
        Select-Object @{ n = 'SqlInstance'; e = { $Target } }, AvailabilityGroup, ReplicaServerName, RoleDesc, JoinStateDesc,
            AvailabilityModeDesc, FailoverModeDesc, SeedingModeDesc, SynchronizationHealthDesc
}

Register-SqlHealthCheck -Name DatabaseStateInAvailabilityGroup -Title 'Availability group databases' -Category 'Always On' -Target SqlInstance `
    -StatusRule @{ SynchronizationHealthDesc = @{ HEALTHY = 'Pass'; PARTIALLY_HEALTHY = 'Warn'; NOT_HEALTHY = 'Fail' } } -Collect {
    param($Target, $Context)
    $sql = $Context.SqlParameters
    $query = "SELECT ar.replica_server_name AS ReplicaServerName, d.name AS DatabaseName,
                     drs.synchronization_health_desc AS SynchronizationHealthDesc,
                     drs.synchronization_state_desc AS SynchronizationStateDesc
              FROM sys.availability_replicas AS ar
              JOIN sys.dm_hadr_database_replica_states AS drs ON drs.replica_id = ar.replica_id
              JOIN sys.databases AS d ON d.database_id = drs.database_id
              ORDER BY ar.replica_server_name, d.name;"
    Invoke-DbaQuery -SqlInstance $Target -Query $query -As PSObject @sql |
        Select-Object @{ n = 'SqlInstance'; e = { $Target } }, ReplicaServerName, DatabaseName, SynchronizationHealthDesc, SynchronizationStateDesc
}
