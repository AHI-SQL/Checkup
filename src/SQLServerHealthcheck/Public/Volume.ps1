# Volume preparation for SQL Server: not part of the health check, kept for the DBA's toolbox.

function Format-SqlServerVolume {
    <#
    .SYNOPSIS
        Formats a volume for SQL Server files: NTFS, 64 KB allocation units, large file records.
    .DESCRIPTION
        ERASES the volume. Run on the server itself, as administrator.
    .EXAMPLE
        Format-SqlServerVolume -DriveLetter E -Label SQLData
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[A-Za-z]$')] [string] $DriveLetter,
        [Parameter(Mandatory)] [string] $Label
    )
    if ($PSCmdlet.ShouldProcess("${DriveLetter}:", 'Format (all data on the volume is erased)')) {
        Format-Volume -DriveLetter $DriveLetter -NewFileSystemLabel $Label -FileSystem NTFS -AllocationUnitSize 65536 -UseLargeFRS -Confirm:$false
    }
}

function Disable-VolumeIndexing {
    <#
    .SYNOPSIS
        Turns off Windows Search indexing on a volume (recommended for SQL Server volumes).
    .EXAMPLE
        Disable-VolumeIndexing -DriveLetter E
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)] [ValidatePattern('^[A-Za-z]$')] [string] $DriveLetter)
    $volume = Get-CimInstance -ClassName Win32_Volume -Filter "DriveLetter = '${DriveLetter}:'"
    if (-not $volume) { throw "Volume ${DriveLetter}: not found." }
    if ($volume.IndexingEnabled -and $PSCmdlet.ShouldProcess("${DriveLetter}:", 'Disable indexing')) {
        Set-CimInstance -InputObject $volume -Property @{ IndexingEnabled = $false }
    }
}
