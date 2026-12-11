# Building blocks of the HTML report.

function ConvertTo-HcHtmlText {
    param([string] $Text)
    [System.Net.WebUtility]::HtmlEncode($Text)
}

function Get-HcResultState {
    <# State of a check for its colour: fail, error, warn, pass or empty. #>
    param($Result)
    if ($Result.Status -eq 'Failed') { return 'error' }
    if ($Result.FailCount) { return 'fail' }
    if ($Result.Status -eq 'Partial' -or $Result.Warnings.Count -or $Result.WarnCount) { return 'warn' }
    if (-not $Result.Rows.Count) { return 'empty' }
    'pass'
}

function New-HcCard {
    param([string] $Label, [string] $Value, [string] $Note, [string] $State)
    "<div class=`"card card-$State`"><span class=`"card-label`">$Label</span><span class=`"card-value`">$(ConvertTo-HcHtmlText $Value)</span><span class=`"card-note`">$(ConvertTo-HcHtmlText $Note)</span></div>`n"
}

function ConvertTo-HcSectionHtml {
    param($Result)
    $html = [System.Text.StringBuilder]::new()
    $state = Get-HcResultState $Result
    [void] $html.Append("<section class=`"check check-$state`" id=`"$($Result.Name)`">`n<div class=`"check-head`">`n")
    [void] $html.Append("<h2>$(ConvertTo-HcHtmlText $Result.Title)</h2>`n<div class=`"badges`">")
    [void] $html.Append("<span class=`"badge`">$(ConvertTo-HcHtmlText $Result.Category)</span>")
    [void] $html.Append("<span class=`"badge`">$($Result.Rows.Count) row$(if ($Result.Rows.Count -ne 1) { 's' })</span>")
    [void] $html.Append(('<span class="badge">{0:N1} s</span>' -f $Result.DurationSeconds))
    if ($Result.FailCount) { [void] $html.Append("<span class=`"badge badge-fail`">$($Result.FailCount) flagged</span>") }
    if ($Result.Status -in 'Failed', 'Partial') { [void] $html.Append("<span class=`"badge badge-error`">$($Result.Status.ToLower())</span>") }
    [void] $html.Append("</div>`n</div>`n")
    if ($Result.Description) { [void] $html.Append("<p class=`"description`">$(ConvertTo-HcHtmlText $Result.Description)</p>`n") }

    foreach ($problem in @($Result.Errors | ForEach-Object { @{ Kind = 'error'; Item = $_ } }) + @($Result.Warnings | ForEach-Object { @{ Kind = 'warning'; Item = $_ } })) {
        [void] $html.Append("<div class=`"callout callout-$($problem.Kind)`"><strong>$(ConvertTo-HcHtmlText $problem.Item.Target)</strong> $(ConvertTo-HcHtmlText $problem.Item.Message)</div>`n")
    }

    if (-not $Result.Rows.Count) {
        [void] $html.Append("<p class=`"empty`">No rows returned.</p>`n</section>`n")
        return $html.ToString()
    }
    [void] $html.Append("<div class=`"table-wrap`">`n<table>`n<thead><tr>")
    foreach ($column in $Result.Columns) { [void] $html.Append("<th scope=`"col`">$(ConvertTo-HcHtmlText (Split-HcColumnName $column))</th>") }
    [void] $html.Append("</tr></thead>`n<tbody>`n")
    foreach ($row in $Result.Rows) {
        [void] $html.Append('<tr>')
        foreach ($column in $Result.Columns) {
            $value = $row[$column]
            $cell = Get-HcCellStatus -Rules $Result.StatusRule -Column $column -Value $value
            $text = (ConvertTo-HcHtmlText $value) -replace "`n", '<br />'
            if ($cell) { [void] $html.Append("<td><span class=`"pill pill-$($cell.ToLower())`">$text</span></td>") }
            else { [void] $html.Append("<td>$text</td>") }
        }
        [void] $html.Append("</tr>`n")
    }
    [void] $html.Append("</tbody>`n</table>`n</div>`n</section>`n")
    $html.ToString()
}

function Split-HcColumnName {
    <# 'NumberLogicalProcessors' -> 'Number Logical Processors'; acronyms kept: 'SQLInstance' -> 'SQL Instance'. #>
    param([string] $Name)
    ($Name -creplace '(?<=[a-z0-9])(?=[A-Z])', ' ' -creplace '(?<=[A-Z])(?=[A-Z][a-z])', ' ').Trim()
}

function Format-HcList {
    <# 'a, b, c and 4 more': short list for the summary cards. #>
    param([string[]] $Item, [string] $Empty, [int] $Max = 3)
    $Item = @($Item | Where-Object { $_ })
    if (-not $Item.Count) { return $Empty }
    if ($Item.Count -le $Max) { return $Item -join ', ' }
    '{0} and {1} more' -f ($Item[0..($Max - 1)] -join ', '), ($Item.Count - $Max)
}
