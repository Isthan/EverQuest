# EverQuest Tools

## Inventory Indexer

`tools/Build-InventoryIndex.ps1` builds a conservative inventory index from EverQuest inventory exports named `<Character>-Inventory.txt`.

The tool reads exports from:

```powershell
C:\Games\EQ Titanium\EQ\*-Inventory.txt
```

Generated output is written under:

```powershell
data\generated\
```

Run a read-only parse summary:

```powershell
.\tools\Build-InventoryIndex.ps1 -SummaryOnly
```

Build the generated index files:

```powershell
.\tools\Build-InventoryIndex.ps1
```

If local PowerShell policy blocks script execution, use the process-local bypass form:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Build-InventoryIndex.ps1
```

Outputs:

- `data/generated/inventory_index.json`
- `data/generated/inventory_index.csv`
- `data/generated/item_summary.csv`

The index preserves the exported fields as normalized row data and adds only conservative derived fields such as character, source file, location area, parsed slot numbers, normalized item name, and empty-slot status. It does not infer item category, class usability, spell status, or shared-bank ownership.

## Inventory Query

`tools/Query-Inventory.ps1` reads the generated inventory index and prints concise terminal tables. It is read-only and does not modify EQ exports or generated index files.

Search by item name:

```powershell
.\tools\Query-Inventory.ps1 -Item "Peridot"
```

Filter by character:

```powershell
.\tools\Query-Inventory.ps1 -Character "Isthan"
```

Filter by location area:

```powershell
.\tools\Query-Inventory.ps1 -LocationArea bank
```

Combine filters:

```powershell
.\tools\Query-Inventory.ps1 -Item "Bone Chips" -LocationArea inventory
```

Report duplicate item rows:

```powershell
.\tools\Query-Inventory.ps1 -DuplicateItems
```

Report provisional v0 raid/common consumables:

```powershell
.\tools\Query-Inventory.ps1 -RaidConsumables
```

The raid consumables report uses a small exact-match list embedded in the query script. It is intentionally provisional and does not infer class spell needs.

## Mangs Gear Analyzer Export

`tools/Export-MangsCharacterImport.ps1` creates Mangs Gear Analyzer compatible `Character_Import` CSVs from the generated inventory index.

Build all character import CSVs:

```powershell
.\tools\Export-MangsCharacterImport.ps1
```

If local PowerShell policy blocks script execution, use:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Export-MangsCharacterImport.ps1
```

Build one character import CSV:

```powershell
.\tools\Export-MangsCharacterImport.ps1 -Character "Animusra"
```

Build equipped-only import CSVs:

```powershell
.\tools\Export-MangsCharacterImport.ps1 -EquippedOnly
```

Build one equipped-only import CSV:

```powershell
.\tools\Export-MangsCharacterImport.ps1 -EquippedOnly -Character "Animusra"
```

Generated files are written to:

```powershell
data\generated\mangs\
```

Each CSV uses the `Character_Import!A3:E168` shape:

```csv
Location,Name,ID,Count,Slots
```

To use with Mangs Gear Analyzer:

1. Open the Mangs workbook.
2. Choose the generated `mangs_character_import_<Character>.csv`.
3. Paste or import the CSV into `Character_Import!A3:E168`.
4. Let the workbook formulas populate the character summary and gear suggestions.

The exporter does not modify the workbook, EQ export files, or generated inventory index. It does not infer gear values, class data, stat weights, clickies, procs, or spell needs.

The equipped-only mode writes `mangs_equipped_only_<Character>.csv` files. It is useful when a full inventory export has more rows than the workbook's `Character_Import!A3:E168` range can hold. It includes equipped slots only, including empty equipped slots.

If local PowerShell policy blocks script execution, use:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Query-Inventory.ps1 -Item "Peridot"
```
