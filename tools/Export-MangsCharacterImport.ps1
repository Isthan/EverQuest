[CmdletBinding()]
param(
    [string]$Character,
    [string]$IndexPath,
    [string]$OutputRoot,
    [switch]$EquippedOnly
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($IndexPath)) {
    $IndexPath = Join-Path $repoRoot 'data\generated\inventory_index.json'
}
if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = Join-Path $repoRoot 'data\generated\mangs'
}

$mangsDataRowLimit = 166

function ConvertTo-SafeFileName {
    param([string]$Value)

    $invalid = [System.IO.Path]::GetInvalidFileNameChars()
    $safe = $Value
    foreach ($char in $invalid) {
        $safe = $safe.Replace([string]$char, '_')
    }
    return $safe
}

function ConvertTo-CsvField {
    param($Value)

    if ($null -eq $Value) {
        return ''
    }

    $text = [string]$Value
    if ($text -match '[,"\r\n]') {
        return '"' + $text.Replace('"', '""') + '"'
    }

    return $text
}

function ConvertTo-CsvLine {
    param([object[]]$Values)

    return (($Values | ForEach-Object { ConvertTo-CsvField $_ }) -join ',')
}

function Normalize-Text {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ''
    }

    return $Value.Trim().ToLowerInvariant()
}

if (-not (Test-Path -LiteralPath $IndexPath -PathType Leaf)) {
    Write-Error "Generated inventory index not found: $IndexPath`nRun:`n.\tools\Build-InventoryIndex.ps1"
    exit 1
}

$loadedIndex = Get-Content -LiteralPath $IndexPath -Raw | ConvertFrom-Json
if ($loadedIndex -is [System.Array]) {
    $allRows = @($loadedIndex)
}
else {
    $allRows = @($loadedIndex)
}

if (-not [string]::IsNullOrWhiteSpace($Character)) {
    $characterNeedle = Normalize-Text $Character
    $allRows = @($allRows | Where-Object { (Normalize-Text $_.character) -eq $characterNeedle })
    if ($allRows.Count -eq 0) {
        Write-Error "No inventory rows found for character '$Character'."
        exit 1
    }
}

[System.IO.Directory]::CreateDirectory($OutputRoot) | Out-Null

$warnings = New-Object System.Collections.Generic.List[object]
$anomalies = New-Object System.Collections.Generic.List[object]
$exports = New-Object System.Collections.Generic.List[object]

$groups = @($allRows | Group-Object character | Sort-Object Name)
foreach ($group in $groups) {
    $characterName = $group.Name
    $safeCharacterName = ConvertTo-SafeFileName $characterName
    $filePrefix = if ($EquippedOnly) { 'mangs_equipped_only' } else { 'mangs_character_import' }
    $outputPath = Join-Path $OutputRoot "$filePrefix`_$safeCharacterName.csv"
    $rows = @(
        $group.Group |
            Where-Object { -not $EquippedOnly -or $_.location_area -eq 'equipped' } |
            Sort-Object { [int]$_.row_number }
    )

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('Location,Name,ID,Count,Slots') | Out-Null

    foreach ($row in $rows) {
        $lines.Add((ConvertTo-CsvLine @(
            $row.raw_location,
            $row.item_name,
            $row.item_id,
            $row.quantity,
            $row.exported_slots
        ))) | Out-Null
    }

    Set-Content -LiteralPath $outputPath -Value $lines.ToArray() -Encoding UTF8

    $csvRows = @(Import-Csv -LiteralPath $outputPath)
    if ($csvRows.Count -ne $rows.Count) {
        $anomalies.Add([pscustomobject]@{
            character = $characterName
            file      = $outputPath
            type      = 'row_count_mismatch'
            detail    = "Inventory index rows=$($rows.Count); generated CSV rows=$($csvRows.Count)."
        }) | Out-Null
    }

    if ($rows.Count -gt $mangsDataRowLimit) {
        $warnings.Add([pscustomobject]@{
            character = $characterName
            file      = $outputPath
            type      = 'mangs_row_limit_exceeded'
            detail    = "Generated CSV has $($rows.Count) data rows; Mangs Character_Import appears to use A3:E168, so more than $mangsDataRowLimit data rows may not fit without extending the sheet."
        }) | Out-Null
    }

    $exports.Add([pscustomobject]@{
        character = $characterName
        rows      = $rows.Count
        file      = $outputPath
    }) | Out-Null
}

[pscustomobject]@{
    mode                = if ($EquippedOnly) { 'equipped_only' } else { 'full_character_import' }
    input_index         = $IndexPath
    output_root         = $OutputRoot
    characters_exported = $exports.Count
    files_created       = @($exports.ToArray())
    warning_count       = $warnings.Count
    warnings            = @($warnings.ToArray())
    anomaly_count       = $anomalies.Count
    anomalies           = @($anomalies.ToArray())
} | ConvertTo-Json -Depth 6
