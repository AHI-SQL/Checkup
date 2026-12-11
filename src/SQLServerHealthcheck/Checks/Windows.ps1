# Checks of the Windows servers (target: Computer).

Register-SqlHealthCheck -Name ComputersInformation -Title 'Computer information' -Category 'Windows' -Target Computer `
    -Description 'Domain, processors and memory of each server.' -Collect {
    param($Target, $Context)
    $win = $Context.WindowsParameters
    Get-DbaComputerSystem -ComputerName $Target @win |
        Select-Object ComputerName, Domain, NumberLogicalProcessors, NumberProcessors, TotalPhysicalMemory
}

Register-SqlHealthCheck -Name IndexingEnabled -Title 'Volume indexing' -Category 'Windows' -Target Computer `
    -Description 'Windows Search indexing of each labelled volume; it should be off on SQL Server volumes.' -Collect {
    param($Target, $Context)
    Get-HcCimInstance -ComputerName $Target -ClassName Win32_Volume -Context $Context |
        Where-Object { $_.Label -and $_.Label -ne 'System Reserved' } |
        Select-Object @{ n = 'ComputerName'; e = { $Target } }, DriveLetter, Label, IndexingEnabled
}

Register-SqlHealthCheck -Name NamingDisabled -Title '8.3 file names' -Category 'Windows' -Target Computer `
    -Description 'Creation of 8.3 short names (fsutil behavior query disable8dot3); recommended value 1 or 3.' -Collect {
    param($Target, $Context)
    [pscustomobject] @{
        ComputerName = $Target
        Setting      = (Invoke-HcRemoteCommand -ComputerName $Target -Context $Context -ScriptBlock { fsutil behavior query disable8dot3 }) -join ' '
    }
}

Register-SqlHealthCheck -Name LastAccessTime -Title 'Last access time' -Category 'Windows' -Target Computer `
    -Description 'Updates of the last access time of files (fsutil behavior query disablelastaccess); recommended value 1 or 3.' -Collect {
    param($Target, $Context)
    [pscustomobject] @{
        ComputerName = $Target
        Setting      = (Invoke-HcRemoteCommand -ComputerName $Target -Context $Context -ScriptBlock { fsutil behavior query disablelastaccess }) -join ' '
    }
}

Register-SqlHealthCheck -Name OperatingSystem -Title 'Operating system' -Category 'Windows' -Target Computer `
    -Description 'Version and active power plan; SQL Server servers should use High performance.' `
    -StatusRule @{ ActivePowerPlan = @{ 'High performance' = 'Pass'; 'Balanced' = 'Fail' } } -Collect {
    param($Target, $Context)
    $win = $Context.WindowsParameters
    Get-DbaOperatingSystem -ComputerName $Target @win |
        Select-Object ComputerName, Architecture, OSVersion, ActivePowerPlan
}

Register-SqlHealthCheck -Name SQLSystemConfiguration -Title 'Service account privileges' -Category 'Windows' -Target Computer `
    -Description 'Instant file initialization and lock pages in memory for the accounts of the SQL Server engines.' -Collect {
    param($Target, $Context)
    $win = $Context.WindowsParameters
    $engineAccounts = @(Get-DbaService -ComputerName $Target -Type Engine @win | ForEach-Object StartName)
    Get-DbaPrivilege -ComputerName $Target @win |
        Where-Object { $_.User -in $engineAccounts } |
        Select-Object ComputerName, User, InstantFileInitialization, LockPagesInMemory
}

Register-SqlHealthCheck -Name OSDiskSpace -Title 'Disk space' -Category 'Windows' -Target Computer `
    -Description 'Capacity, free space and allocation unit size of each volume.' -Collect {
    param($Target, $Context)
    $win = $Context.WindowsParameters
    Get-DbaDiskSpace -ComputerName $Target -Unit $Context.Configuration.Report.DiskSizeUnit @win |
        Select-Object ComputerName, Name, Label, Capacity, Free, PercentFree, BlockSize, FileSystem
}

Register-SqlHealthCheck -Name SQLServerServiceState -Title 'SQL Server services' -Category 'Windows' -Target Computer `
    -Description 'State, start mode and account of the SQL Server services.' `
    -StatusRule @{ State = @{ Running = 'Pass'; Stopped = 'Fail' } } -Collect {
    param($Target, $Context)
    $win = $Context.WindowsParameters
    Get-DbaService -ComputerName $Target @win |
        Select-Object ComputerName, ServiceName, ServiceType, DisplayName, StartName, State, StartMode
}
