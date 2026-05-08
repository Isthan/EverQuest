[CmdletBinding()]
param(
    [string]$InputRoot = 'C:\Games\EQ Titanium\EQ',
    [string]$OutputRoot,
    [switch]$SummaryOnly
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = Join-Path $repoRoot 'data\generated'
}

$inventoryPattern = '*-Inventory.txt'
$expectedHeader = @('Location', 'Name', 'ID', 'Count', 'Slots')
$equippedSlots = @(
    'Charm', 'Ear', 'Head', 'Face', 'Neck', 'Shoulders', 'Arms', 'Back',
    'Wrist', 'Hands', 'Primary', 'Secondary', 'Fingers', 'Chest', 'Legs',
    'Feet', 'Waist', 'Range', 'Ammo', 'Held'
)

function Add-Anomaly {
    param(
        [System.Collections.Generic.List[object]]$Anomalies,
        [string]$File,
        [int]$Line,
        [string]$Type,
        [string]$Detail
    )

    $Anomalies.Add([pscustomobject]@{
        file   = $File
        line   = $Line
        type   = $Type
        detail = $Detail
    }) | Out-Null
}

function Convert-ToIntOrNull {
    param(
        [string]$Value,
        [ref]$Parsed
    )

    $tmp = 0
    if ([int]::TryParse($Value, [ref]$tmp)) {
        $Parsed.Value = $tmp
        return $true
    }

    $Parsed.Value = $null
    return $false
}

function Normalize-ItemName {
    param([string]$Name)

    if ($null -eq $Name) {
        return ''
    }

    return $Name.Trim().ToLowerInvariant()
}

function Get-LocationParts {
    param([string]$Location)

    $locationArea = 'unknown'
    $topSlotName = $Location
    $topSlotIndex = $null
    $innerSlotIndex = $null

    if ($equippedSlots -contains $Location) {
        $locationArea = 'equipped'
    }
    elseif ($Location -match '^General(?<top>\d+)-Slot(?<inner>\d+)$') {
        $locationArea = 'inventory'
        $topSlotIndex = [int]$Matches.top
        $topSlotName = "General$topSlotIndex"
        $innerSlotIndex = [int]$Matches.inner
    }
    elseif ($Location -match '^General(?<top>\d+)$') {
        $locationArea = 'inventory'
        $topSlotIndex = [int]$Matches.top
        $topSlotName = "General$topSlotIndex"
    }
    elseif ($Location -match '^Bank(?<top>\d+)-Slot(?<inner>\d+)$') {
        $locationArea = 'bank'
        $topSlotIndex = [int]$Matches.top
        $topSlotName = "Bank$topSlotIndex"
        $innerSlotIndex = [int]$Matches.inner
    }
    elseif ($Location -match '^Bank(?<top>\d+)$') {
        $locationArea = 'bank'
        $topSlotIndex = [int]$Matches.top
        $topSlotName = "Bank$topSlotIndex"
    }
    elseif ($Location -match '^SharedBank(?<top>\d+)$') {
        $locationArea = 'shared_bank'
        $topSlotIndex = [int]$Matches.top
        $topSlotName = "SharedBank$topSlotIndex"
    }

    return [pscustomobject]@{
        location_area    = $locationArea
        top_slot_name    = $topSlotName
        top_slot_index   = $topSlotIndex
        inner_slot_index = $innerSlotIndex
    }
}

function Get-UniqueJoined {
    param(
        [object[]]$Rows,
        [string]$Property
    )

    return (($Rows |
        ForEach-Object { $_.$Property } |
        Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
        Sort-Object -Unique) -join '; ')
}

$anomalies = New-Object System.Collections.Generic.List[object]
$rows = New-Object System.Collections.Generic.List[object]

if (-not (Test-Path -Path $InputRoot -PathType Container)) {
    throw "Input root not found: $InputRoot"
}

$inventoryFiles = @(Get-ChildItem -Path (Join-Path $InputRoot $inventoryPattern) -File | Sort-Object Name)

foreach ($file in $inventoryFiles) {
    $character = $file.BaseName -replace '-Inventory$', ''
    $lines = @(Get-Content -LiteralPath $file.FullName)

    if ($lines.Count -eq 0) {
        Add-Anomaly $anomalies $file.Name 0 'empty_file' 'Inventory export file has no content.'
        continue
    }

    $header = @($lines[0] -split "`t", -1)
    if (($header.Count -ne $expectedHeader.Count) -or (@(Compare-Object $expectedHeader $header -SyncWindow 0).Count -gt 0)) {
        Add-Anomaly $anomalies $file.Name 1 'unexpected_header' "Expected '$($expectedHeader -join "`t")' but found '$($header -join "`t")'."
    }

    for ($lineIndex = 1; $lineIndex -lt $lines.Count; $lineIndex++) {
        $lineNumber = $lineIndex + 1
        $columns = @($lines[$lineIndex] -split "`t", -1)

        if ($columns.Count -ne 5) {
            Add-Anomaly $anomalies $file.Name $lineNumber 'bad_column_count' "Expected 5 columns but found $($columns.Count). Row skipped."
            continue
        }

        $rawLocation = $columns[0]
        $itemName = $columns[1]

        $itemIdRef = [ref]$null
        if (-not (Convert-ToIntOrNull $columns[2] $itemIdRef)) {
            Add-Anomaly $anomalies $file.Name $lineNumber 'bad_item_id' "Could not parse item ID '$($columns[2])'."
        }

        $quantityRef = [ref]$null
        if (-not (Convert-ToIntOrNull $columns[3] $quantityRef)) {
            Add-Anomaly $anomalies $file.Name $lineNumber 'bad_quantity' "Could not parse count '$($columns[3])'."
        }

        $slotsRef = [ref]$null
        if (-not (Convert-ToIntOrNull $columns[4] $slotsRef)) {
            Add-Anomaly $anomalies $file.Name $lineNumber 'bad_slots' "Could not parse slots '$($columns[4])'."
        }

        $location = Get-LocationParts $rawLocation
        if ($location.location_area -eq 'unknown') {
            Add-Anomaly $anomalies $file.Name $lineNumber 'unknown_location' "Unknown location '$rawLocation'."
        }

        $isEmpty = ($itemName -eq 'Empty' -and $itemIdRef.Value -eq 0)
        if (($itemName -eq 'Empty') -ne ($itemIdRef.Value -eq 0)) {
            Add-Anomaly $anomalies $file.Name $lineNumber 'ambiguous_empty_marker' "Name='$itemName', ID='$($itemIdRef.Value)'."
        }

        $rows.Add([pscustomobject]@{
            character            = $character
            source_file          = $file.Name
            export_modified_at   = $file.LastWriteTime.ToString('o')
            row_number           = $lineNumber
            raw_location         = $rawLocation
            location_area        = $location.location_area
            top_slot_name        = $location.top_slot_name
            top_slot_index       = $location.top_slot_index
            inner_slot_index     = $location.inner_slot_index
            item_name            = $itemName
            item_name_normalized = Normalize-ItemName $itemName
            item_id              = $itemIdRef.Value
            quantity             = $quantityRef.Value
            exported_slots       = $slotsRef.Value
            is_empty             = $isEmpty
        }) | Out-Null
    }
}

$rowArray = @($rows.ToArray())
$nonEmptyRows = @($rowArray | Where-Object { -not $_.is_empty })
$summaryRows = @(
    $nonEmptyRows |
        Group-Object item_id, item_name_normalized |
        Sort-Object {
            $first = $_.Group | Select-Object -First 1
            $first.item_name_normalized
        } |
        ForEach-Object {
            $group = @($_.Group)
            $first = $group[0]
            [pscustomobject]@{
                item_id              = $first.item_id
                item_name_normalized = $first.item_name_normalized
                display_name         = $first.item_name
                total_quantity       = (($group | Measure-Object quantity -Sum).Sum)
                row_count            = $group.Count
                characters           = Get-UniqueJoined $group 'character'
                location_areas       = Get-UniqueJoined $group 'location_area'
                locations            = Get-UniqueJoined $group 'raw_location'
                source_files         = Get-UniqueJoined $group 'source_file'
            }
        }
)

$outputFiles = [ordered]@{
    inventory_index_json = Join-Path $OutputRoot 'inventory_index.json'
    inventory_index_csv  = Join-Path $OutputRoot 'inventory_index.csv'
    item_summary_csv     = Join-Path $OutputRoot 'item_summary.csv'
}

if (-not $SummaryOnly) {
    [System.IO.Directory]::CreateDirectory($OutputRoot) | Out-Null
    $rowArray | ConvertTo-Json -Depth 4 | Set-Content -Path $outputFiles.inventory_index_json -Encoding UTF8
    $rowArray | Export-Csv -Path $outputFiles.inventory_index_csv -NoTypeInformation -Encoding UTF8
    $summaryRows | Export-Csv -Path $outputFiles.item_summary_csv -NoTypeInformation -Encoding UTF8
}

[pscustomobject]@{
    mode                 = if ($SummaryOnly) { 'summary_only' } else { 'write' }
    input_root           = $InputRoot
    output_root          = $OutputRoot
    files_parsed         = $inventoryFiles.Count
    rows_emitted         = $rowArray.Count
    non_empty_item_count = $nonEmptyRows.Count
    summary_rows         = $summaryRows.Count
    output_files         = if ($SummaryOnly) { $null } else { $outputFiles }
    anomaly_count        = $anomalies.Count
    anomalies            = @($anomalies.ToArray())
} | ConvertTo-Json -Depth 6
