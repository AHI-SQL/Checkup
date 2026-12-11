function ConvertTo-SqlHealthCheckHtml {
    <#
    .SYNOPSIS
        Renders a run of Invoke-SqlHealthCheck as one self-contained HTML page.

    .DESCRIPTION
        The style sheet (Assets\report.css, or -CssPath) is embedded: the page needs no other file,
        so it can be mailed or archived as it is. The page has a summary, a navigation by category
        and one section per check; every value is HTML-encoded.

    .EXAMPLE
        Invoke-SqlHealthCheck -Configuration $config | ConvertTo-SqlHealthCheckHtml | Set-Content report.html -Encoding UTF8
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)] [psobject] $Run,
        [string] $CssPath = (Join-Path (Join-Path $script:HcModuleRoot 'Assets') 'report.css')
    )
    process {
        $css = Get-Content -LiteralPath $CssPath -Raw -Encoding UTF8
        $ran = @($Run.Results | Where-Object { $_.Status -notin 'Disabled', 'NoTarget' })
        $notRun = @($Run.Results | Where-Object { $_.Status -in 'Disabled', 'NoTarget' })
        $failedChecks = @($ran | Where-Object { $_.Status -in 'Failed', 'Partial' })
        $rowCount = Get-HcSum @($ran | ForEach-Object { $_.Rows.Count })
        $failCells = Get-HcSum @($ran | ForEach-Object FailCount)
        $passCells = Get-HcSum @($ran | ForEach-Object PassCount)

        $html = [System.Text.StringBuilder]::new()
        $title = ConvertTo-HcHtmlText $Run.Title
        [void] $html.Append("<!DOCTYPE html>`n<html lang=`"en`">`n<head>`n<meta charset=`"utf-8`" />`n")
        [void] $html.Append("<meta name=`"viewport`" content=`"width=device-width, initial-scale=1`" />`n")
        [void] $html.Append("<title>$title - $($Run.StartTime.ToString('yyyy-MM-dd HH:mm'))</title>`n<style>`n$css`n</style>`n</head>`n<body>`n")

        # Navigation
        [void] $html.Append("<nav class=`"sidebar`">`n<div class=`"brand`"><span class=`"brand-mark`">HC</span><span>$title</span></div>`n")
        foreach ($group in $ran | Group-Object Category) {
            [void] $html.Append("<p class=`"nav-group`">$(ConvertTo-HcHtmlText $group.Name)</p>`n<ul>`n")
            foreach ($result in $group.Group) {
                $state = Get-HcResultState $result
                [void] $html.Append("<li><a href=`"#$($result.Name)`"><span class=`"dot dot-$state`"></span>$(ConvertTo-HcHtmlText $result.Title)<span class=`"nav-count`">$($result.Rows.Count)</span></a></li>`n")
            }
            [void] $html.Append("</ul>`n")
        }
        [void] $html.Append("</nav>`n<main>`n")

        # Header and summary
        [void] $html.Append("<header class=`"report-header`">`n<p class=`"eyebrow`">Health check report</p>`n<h1>$title</h1>`n")
        [void] $html.Append(('<p class="meta">{0} &#183; {1:N1} s &#183; {2}</p>' -f $Run.StartTime.ToString('dddd d MMMM yyyy, HH:mm', [Globalization.CultureInfo]::InvariantCulture), $Run.DurationSeconds, (ConvertTo-HcHtmlText $Run.RunBy)) + "`n")
        [void] $html.Append("<div class=`"cards`">`n")
        [void] $html.Append((New-HcCard -Label 'Checks run' -Value "$($ran.Count)" -Note "$($notRun.Count) not run" -State 'neutral'))
        [void] $html.Append((New-HcCard -Label 'Rows collected' -Value ('{0:N0}' -f [int] $rowCount) -Note 'across all sections' -State 'neutral'))
        [void] $html.Append((New-HcCard -Label 'Values flagged' -Value "$([int] $failCells)" -Note "$([int] $passCells) as expected" -State $(if ($failCells) { 'fail' } else { 'pass' })))
        [void] $html.Append((New-HcCard -Label 'Checks with errors' -Value "$($failedChecks.Count)" -Note (Format-HcList -Item @($failedChecks | ForEach-Object Title) -Empty 'every target answered') -State $(if ($failedChecks) { 'warn' } else { 'pass' })))
        [void] $html.Append("</div>`n<div class=`"scope`">`n")
        foreach ($scope in @(
                @{ Label = 'Computers'; Items = $Run.Targets.Computers },
                @{ Label = 'SQL Server instances'; Items = $Run.Targets.SqlInstances },
                @{ Label = 'Listeners'; Items = $Run.Targets.Listeners })) {
            if (-not @($scope.Items).Count) { continue }
            $chips = (@($scope.Items) | ForEach-Object { "<span class=`"chip`">$(ConvertTo-HcHtmlText $_)</span>" }) -join ''
            [void] $html.Append("<div class=`"scope-row`"><span class=`"scope-label`">$($scope.Label)</span>$chips</div>`n")
        }
        [void] $html.Append("</div>`n</header>`n")

        # Sections
        foreach ($result in $ran) { [void] $html.Append((ConvertTo-HcSectionHtml $result)) }
        if ($notRun) {
            [void] $html.Append("<section class=`"check check-muted`" id=`"not-run`">`n<div class=`"check-head`"><h2>Not run</h2></div>`n<ul class=`"not-run`">`n")
            foreach ($result in $notRun) {
                $why = if ($result.Status -eq 'Disabled') { 'disabled in the configuration' } else { "no $($result.Target.ToLower()) to check" }
                [void] $html.Append("<li><strong>$(ConvertTo-HcHtmlText $result.Title)</strong> <span>$why</span></li>`n")
            }
            [void] $html.Append("</ul>`n</section>`n")
        }
        [void] $html.Append("<footer>Generated by SQLServerHealthcheck $script:HcModuleVersion &#183; $($Run.EndTime.ToString('yyyy-MM-dd HH:mm:ss'))</footer>`n</main>`n</body>`n</html>`n")
        $html.ToString()
    }
}
