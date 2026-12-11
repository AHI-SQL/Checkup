# Turns the objects returned by the checks into plain rows of strings, shared by every output format.

function Format-HcValue {
    <# Text of one value: dates in ISO form, collections joined, sizes as dbatools prints them. #>
    param($Value)
    if ($null -eq $Value -or $Value -is [System.DBNull]) { return '' }
    if ($Value -is [datetime]) {
        if ($Value -eq [datetime]::MinValue) { return '' }
        return $Value.ToString('yyyy-MM-dd HH:mm:ss')
    }
    if ($Value -is [timespan]) { return $Value.ToString('c') }
    if ($Value -is [string]) { return $Value.Trim() }
    if ($Value -is [System.Collections.IEnumerable]) {
        return (@($Value | ForEach-Object { Format-HcValue $_ }) -join "`n").Trim()
    }
    return [string] $Value
}

function ConvertTo-HcRow {
    <#
        Converts the objects of a check into ordered dictionaries of strings, with the same columns
        for every row (the union of the properties, in order of appearance).
    #>
    param([object[]] $InputObject)
    $columns = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $InputObject) {
        foreach ($property in $item.PSObject.Properties) {
            if (-not $columns.Contains($property.Name)) { $columns.Add($property.Name) }
        }
    }
    $rows = foreach ($item in $InputObject) {
        $row = [ordered] @{}
        foreach ($column in $columns) {
            $property = $item.PSObject.Properties[$column]   # rows may lack some columns
            $row[$column] = if ($property) { Format-HcValue $property.Value } else { '' }
        }
        $row
    }
    [pscustomobject] @{ Columns = @($columns); Rows = @($rows) }
}

function Get-HcCellStatus {
    <# Status of a cell from the rules of its check: Pass, Warn, Fail or $null. #>
    param([System.Collections.IDictionary] $Rules, [string] $Column, [string] $Value)
    if (-not $Rules -or -not $Rules.Contains($Column)) { return $null }
    $rule = $Rules[$Column]
    if ($rule -is [scriptblock]) { $status = & $rule $Value } else { $status = $rule[$Value] }
    if ($status -in 'Pass', 'Warn', 'Fail') { return $status }
    return $null
}

function ConvertTo-HcJson {
    <# JSON of a run: plain values only (the rows are already strings). #>
    param($Run)
    [ordered] @{
        title           = $Run.Title
        startTime       = $Run.StartTime.ToString('o')
        endTime         = $Run.EndTime.ToString('o')
        durationSeconds = $Run.DurationSeconds
        runBy           = $Run.RunBy
        targets         = $Run.Targets
        results         = @(foreach ($r in $Run.Results) {
                [ordered] @{
                    name            = $r.Name
                    title           = $r.Title
                    category        = $r.Category
                    target          = $r.Target
                    status          = $r.Status
                    durationSeconds = $r.DurationSeconds
                    flagged         = [ordered] @{ pass = $r.PassCount; warn = $r.WarnCount; fail = $r.FailCount }
                    errors          = @($r.Errors)
                    warnings        = @($r.Warnings)
                    columns         = @($r.Columns)
                    rows            = @($r.Rows | ForEach-Object { [pscustomobject] $_ })
                }
            })
    } | ConvertTo-Json -Depth 8
}

function Get-HcSum {
    <# Sum of numbers; 0 for an empty list (Measure-Object then has no Sum under strict mode). #>
    param([object[]] $Number)
    $total = 0
    foreach ($n in $Number) { $total += [double] $n }
    $total
}
