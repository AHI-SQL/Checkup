# Remote access to Windows servers outside dbatools, with the credential of the run when there is one.

function Get-HcCimInstance {
    <# Get-CimInstance on a remote computer (WinRM). #>
    param([Parameter(Mandatory)] [string] $ComputerName, [Parameter(Mandatory)] [string] $ClassName, [Parameter(Mandatory)] $Context)
    if (-not $Context.Credential) { return Get-CimInstance -ClassName $ClassName -ComputerName $ComputerName -ErrorAction Stop }
    $session = New-CimSession -ComputerName $ComputerName -Credential $Context.Credential -ErrorAction Stop
    try { Get-CimInstance -ClassName $ClassName -CimSession $session -ErrorAction Stop }
    finally { Remove-CimSession -CimSession $session }
}

function Invoke-HcRemoteCommand {
    <# Invoke-Command on a remote computer (WinRM). #>
    param([Parameter(Mandatory)] [string] $ComputerName, [Parameter(Mandatory)] [scriptblock] $ScriptBlock, [Parameter(Mandatory)] $Context)
    $remote = @{ ComputerName = $ComputerName; ScriptBlock = $ScriptBlock; ErrorAction = 'Stop' }
    if ($Context.Credential) { $remote.Credential = $Context.Credential }
    Invoke-Command @remote
}
