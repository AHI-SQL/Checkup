# Logging: one file per run, also written to the verbose stream.

$script:HcLogFile = $null

function Write-HcLog {
    <# Writes a line to the log file of the run, when one was started with Start-SqlHealthCheckLog. #>
    param(
        [Parameter(Mandatory)] [string] $Message,
        [ValidateSet('INFO', 'WARN', 'ERROR')] [string] $Level = 'INFO'
    )
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Verbose $line
    if ($script:HcLogFile) { Add-Content -LiteralPath $script:HcLogFile -Value $line -Encoding UTF8 }
}
