function Export-SqlHealthCheckReport {
    <#
    .SYNOPSIS
        Writes a run to report files: HTML (self-contained page) and/or JSON (for other tools).

    .DESCRIPTION
        Files are named <Prefix>_<yyyyMMdd_HHmmss>.<ext> after the start of the run, in -Path
        (created if missing). Returns the files written.

    .EXAMPLE
        Invoke-SqlHealthCheck -Configuration $config | Export-SqlHealthCheckReport -Path .\Reports -Format Html, Json
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)] [psobject] $Run,
        [Parameter(Mandatory)] [string] $Path,
        [ValidateSet('Html', 'Json')] [string[]] $Format = 'Html',
        [string] $Prefix = 'HealthCheck'
    )
    process {
        if (-not (Test-Path -LiteralPath $Path)) { [void] (New-Item -ItemType Directory -Path $Path) }
        $base = Join-Path $Path ('{0}_{1}' -f $Prefix, $Run.StartTime.ToString('yyyyMMdd_HHmmss'))
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        foreach ($f in $Format | Select-Object -Unique) {
            $file = "$base.$($f.ToLower())"
            $content = if ($f -eq 'Html') { ConvertTo-SqlHealthCheckHtml -Run $Run } else { ConvertTo-HcJson -Run $Run }
            [System.IO.File]::WriteAllText($file, $content, $utf8)
            Write-HcLog "$f report written: $file"
            Get-Item -LiteralPath $file
        }
    }
}

function Send-SqlHealthCheckReport {
    <#
    .SYNOPSIS
        Mails report files with a short summary of the run, using the Email section of the configuration.

    .DESCRIPTION
        Uses Send-MailMessage (Windows PowerShell 5.1 and PowerShell 7). When Email.CredentialFile is
        set, the SMTP credential is read from it (see New-SqlHealthCheckCredential); otherwise the
        message is sent without authentication.

    .EXAMPLE
        Send-SqlHealthCheckReport -Configuration $config -Run $run -Attachment $files
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Configuration,
        [Parameter(Mandatory)] [psobject] $Run,
        [Parameter(Mandatory)] [string[]] $Attachment
    )
    $email = $Configuration.Email
    foreach ($setting in 'SmtpServer', 'From') { if (-not $email[$setting]) { throw "Email.$setting is not set in the configuration." } }
    if (-not @($email.To).Count) { throw 'Email.To is not set in the configuration.' }

    $ran = @($Run.Results | Where-Object { $_.Status -notin 'Disabled', 'NoTarget' })
    $flagged = Get-HcSum @($ran | ForEach-Object FailCount)
    $errors = @($ran | Where-Object { $_.Status -in 'Failed', 'Partial' })
    $body = @(
        "$($Run.Title), $($Run.StartTime.ToString('yyyy-MM-dd HH:mm'))"
        ''
        "Checks run:          $($ran.Count)"
        "Values flagged:      $([int] $flagged)"
        "Checks with errors:  $($errors.Count)$(if ($errors) { ' (' + (($errors | ForEach-Object Title) -join ', ') + ')' })"
        ''
        'The full report is attached.'
    ) -join "`r`n"

    $mail = @{
        SmtpServer  = $email.SmtpServer
        Port        = [int] $email.Port
        From        = $email.From
        To          = @($email.To)
        Subject     = '{0} - {1}' -f $email.Subject, $Run.StartTime.ToString('yyyy-MM-dd')
        Body        = $body
        Attachments = $Attachment
        Encoding    = [System.Text.Encoding]::UTF8
        UseSsl      = [bool] $email.UseSsl
        ErrorAction = 'Stop'
    }
    if ($email.CredentialFile) {
        if (-not (Test-Path -LiteralPath $email.CredentialFile)) { throw "SMTP credential file not found: $($email.CredentialFile). Create it with New-SqlHealthCheckCredential." }
        $mail.Credential = Import-Clixml -LiteralPath $email.CredentialFile
    }
    if ($PSCmdlet.ShouldProcess(($email.To -join ', '), 'Send health check report')) {
        # Send-MailMessage is obsolete in PowerShell 7 but still works; the warning is noise here.
        Send-MailMessage @mail -WarningAction SilentlyContinue
        Write-HcLog "Report mailed to $($email.To -join ', ')"
    }
}

function New-SqlHealthCheckCredential {
    <#
    .SYNOPSIS
        Stores the SMTP credential for Send-SqlHealthCheckReport, encrypted for the current user.

    .DESCRIPTION
        Export-Clixml protects the password with DPAPI: only the same Windows account, on the same
        machine, can read it back. Run it as the account of the scheduled task, then set
        Email.CredentialFile to the path.

    .EXAMPLE
        New-SqlHealthCheckCredential -Path .\smtp.cred.xml -Credential (Get-Credential)
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [pscredential] $Credential
    )
    if ($PSCmdlet.ShouldProcess($Path, 'Store SMTP credential')) {
        $Credential | Export-Clixml -LiteralPath $Path
        Get-Item -LiteralPath $Path
    }
}

function Remove-SqlHealthCheckOldFile {
    <#
    .SYNOPSIS
        Deletes reports or logs older than a number of days (retention).
    .EXAMPLE
        Remove-SqlHealthCheckOldFile -Path .\Reports -Days 30
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [int] $Days,
        [string[]] $Include = @('*.html', '*.json', '*.log')
    )
    if ($Days -le 0 -or -not (Test-Path -LiteralPath $Path)) { return }
    $limit = (Get-Date).AddDays(-$Days)
    foreach ($file in Get-ChildItem -LiteralPath $Path -File | Where-Object { $_.LastWriteTime -lt $limit }) {
        if (-not @($Include | Where-Object { $file.Name -like $_ })) { continue }
        if ($PSCmdlet.ShouldProcess($file.FullName, 'Delete')) {
            Remove-Item -LiteralPath $file.FullName
            Write-HcLog "Deleted old file $($file.FullName)"
        }
    }
}

function Start-SqlHealthCheckLog {
    <#
    .SYNOPSIS
        Starts a log file for the run: every step of the module is then written to it.
    .EXAMPLE
        Start-SqlHealthCheckLog -Directory .\Logs
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $Directory,
        [string] $Prefix = 'HealthCheck'
    )
    if (-not (Test-Path -LiteralPath $Directory)) { [void] (New-Item -ItemType Directory -Path $Directory) }
    $script:HcLogFile = Join-Path $Directory ('{0}_{1}.log' -f $Prefix, (Get-Date -Format 'yyyyMMdd_HHmmss'))
    [void] (New-Item -ItemType File -Path $script:HcLogFile -Force)
    Write-HcLog "Log started (SQLServerHealthcheck $script:HcModuleVersion, PowerShell $($PSVersionTable.PSVersion))"
    $script:HcLogFile
}
