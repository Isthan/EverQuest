[CmdletBinding()]
param(
    [string]$Item,
    [string]$Character,
    [string]$LocationArea,
    [switch]$DuplicateItems,
    [switch]$RaidConsumables,
    [int]$Limit = 80
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$generatedRoot = Join-Path $repoRoot 'data\generated'
$inventoryIndexPath = Join-Path $generatedRoot 'inventory_index.json'
$itemSummaryPath = Join-Path $generatedRoot 'item_summary.csv'
$validLocationAreas = @('equipped', 'inventory', 'bank', 'shared_bank')

# v0 provisional curated list. Exact normalized-name matches only.
$raidConsumableNames = @(
    'arrow',
    'bandages',
    'bat wing',
    'bone chips',
    'fish scales',
    'peridot',
    'ration',
    'shuriken',
    'water flask'
)

function Show-Usage {
    Write-Output 'Inventory query examples:'
    Write-Output '  .\tools\Query-Inventory.ps1 -Item "Peridot"'
    Write-Output '  .\tools\Query-Inventory.ps1 -Character "Isthan"'
    Write-Output '  .\tools\Query-Inventory.ps1 -LocationArea bank'
    Write-Output '  .\tools\Query-Inventory.ps1 -Item "Bone Chips" -LocationArea inventory'
    Write-Output '  .\tools\Query-Inventory.ps1 -DuplicateItems'
    Write-Output '  .\tools\Query-Inventory.ps1 -RaidConsumables'
    Write-Output ''
    Write-Output 'Use -Limit <n> to change the default maximum displayed rows.'
}

function Assert-GeneratedFiles {
    $missing = @()
    if (-not (Test-Path -LiteralPath $inventoryIndexPath -PathType Leaf)) {
        $missing += $inventoryIndexPath
    }
    if (-not (Test-Path -LiteralPath $itemSummaryPath -PathType Leaf)) {
        $missing += $itemSummaryPath
    }

    if ($missing.Count -gt 0) {
        Write-Error ("Generated inventory files are missing:`n{0}`nRun:`n.\tools\Build-InventoryIndex.ps1" -f ($missing -join "`n"))
        exit 1
    }
}

function Normalize-SearchText {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ''
    }

    return $Value.Trim().ToLowerInvariant()
}

function Get-QuantitySum {
    param([object[]]$Rows)

    if ($null -eq $Rows -or $Rows.Count -eq 0) {
        return 0
    }

    $sum = ($Rows | Measure-Object quantity -Sum).Sum
    if ($null -eq $sum) {
        return 0
    }

    return [int]$sum
}

$hasAnyModeOrFilter = (
    -not [string]::IsNullOrWhiteSpace($Item) -or
    -not [string]::IsNullOrWhiteSpace($Character) -or
    -not [string]::IsNullOrWhiteSpace($LocationArea) -or
    $DuplicateItems.IsPresent -or
    $RaidConsumables.IsPresent
)

if (-not $hasAnyModeOrFilter) {
    Show-Usage
    exit 0
}

if ($Limit -lt 1) {
    Write-Error 'Limit must be 1 or greater.'
    exit 1
}

if (-not [string]::IsNullOrWhiteSpace($LocationArea)) {
    $LocationArea = $LocationArea.Trim().ToLowerInvariant()
    if ($validLocationAreas -notcontains $LocationArea) {
        Write-Error "Unknown location area '$LocationArea'. Valid values: $($validLocationAreas -join ', ')."
        exit 1
    }
}

Assert-GeneratedFiles

$loadedIndex = Get-Content -LiteralPath $inventoryIndexPath -Raw | ConvertFrom-Json
if ($loadedIndex -is [System.Array]) {
    $allRows = @($loadedIndex)
}
else {
    $allRows = @($loadedIndex)
}
$itemSummary = @(Import-Csv -LiteralPath $itemSummaryPath)

$rows = @($allRows | Where-Object { -not $_.is_empty })

if (-not [string]::IsNullOrWhiteSpace($Item)) {
    $itemNeedle = Normalize-SearchText $Item
    $escapedNeedle = [System.Management.Automation.WildcardPattern]::Escape($itemNeedle)
    $rows = @($rows | Where-Object {
        $_.item_name_normalized -like "*$escapedNeedle*"
    })
}

if (-not [string]::IsNullOrWhiteSpace($Character)) {
    $characterNeedle = Normalize-SearchText $Character
    $rows = @($rows | Where-Object { (Normalize-SearchText $_.character) -eq $characterNeedle })
}

if (-not [string]::IsNullOrWhiteSpace($LocationArea)) {
    $rows = @($rows | Where-Object { $_.location_area -eq $LocationArea })
}

if ($DuplicateItems.IsPresent) {
    $duplicateRows = @(
        $rows |
            Group-Object item_id, item_name_normalized |
            Where-Object { $_.Count -gt 1 } |
            Sort-Object Count -Descending |
            Select-Object -First $Limit |
            ForEach-Object {
                $group = @($_.Group)
                $first = $group[0]
                [pscustomobject]@{
                    item_name      = $first.item_name
                    item_id        = $first.item_id
                    total_quantity = (($group | Measure-Object quantity -Sum).Sum)
                    row_count      = $group.Count
                    characters     = (($group | ForEach-Object { $_.character } | Sort-Object -Unique) -join ', ')
                }
            }
    )

    Write-Output "Duplicate item rows: showing $($duplicateRows.Count) of $(@($rows | Group-Object item_id, item_name_normalized | Where-Object { $_.Count -gt 1 }).Count) duplicate groups from $($rows.Count) matching non-empty rows."
    if ($itemSummary.Count -gt 0) {
        Write-Output "Summary source available: $itemSummaryPath"
    }
    $duplicateRows | Format-Table -AutoSize
    exit 0
}

if ($RaidConsumables.IsPresent) {
    $consumableRows = @($rows | Where-Object { $raidConsumableNames -contains $_.item_name_normalized })
    $reportRows = @(
        $consumableRows |
            Group-Object item_id, item_name_normalized |
            Sort-Object {
                $first = $_.Group | Select-Object -First 1
                $first.item_name_normalized
            } |
            ForEach-Object {
                $group = @($_.Group)
                $first = $group[0]
                $equipped = @($group | Where-Object { $_.location_area -eq 'equipped' })
                $inventory = @($group | Where-Object { $_.location_area -eq 'inventory' })
                $bank = @($group | Where-Object { $_.location_area -eq 'bank' })
                $sharedBank = @($group | Where-Object { $_.location_area -eq 'shared_bank' })

                [pscustomobject]@{
                    item_name            = $first.item_name
                    item_id              = $first.item_id
                    total_quantity       = Get-QuantitySum $group
                    equipped_quantity    = Get-QuantitySum $equipped
                    inventory_quantity   = Get-QuantitySum $inventory
                    bank_quantity        = Get-QuantitySum $bank
                    shared_bank_quantity = Get-QuantitySum $sharedBank
                    characters           = (($group | ForEach-Object { $_.character } | Sort-Object -Unique) -join ', ')
                }
            }
    )

    Write-Output "Raid/common consumables v0: showing $($reportRows.Count) curated items from $($consumableRows.Count) matching rows."
    Write-Output "Curated exact-match list: $($raidConsumableNames -join ', ')"
    $reportRows | Select-Object -First $Limit | Format-Table -AutoSize
    exit 0
}

$displayRows = @(
    $rows |
        Sort-Object character, location_area, raw_location, item_name |
        Select-Object -First $Limit |
        Select-Object character, location_area, raw_location, item_name, quantity, item_id
)

Write-Output "Matching non-empty rows: $($rows.Count). Showing $($displayRows.Count)."
$displayRows | Format-Table -AutoSize
