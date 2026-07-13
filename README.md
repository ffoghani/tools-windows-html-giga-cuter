# Split-HTML.ps1

A PowerShell script to split a large HTML file into multiple smaller,
fully valid HTML documents — without breaking tag structure or internal links.

## Features

- Splits one HTML file into 2–500 parts (default: 3)
- Smart cut points: never cuts inside a tag or at high nesting depth
- Each output file is a complete HTML document with `<!DOCTYPE>`, `<head>`, and `<body>`
- Auto-reopens/closes tags at every split boundary
- Auto-updates internal anchor links (`href="#id"`) to point to the correct output file
- Injects a fixed navigation bar into each part for easy cross-part navigation
- Fully interactive: prompts for file path and chunk count if not provided

## Requirements

- Windows PowerShell 5.1 or PowerShell 7+
- No additional packages needed

## Usage

### Interactive mode (recommended)
```powershell
.\Split-HTML.ps1

The script will prompt for:
1. Path to the input HTML file
2. Number of output parts (2–500)

### With parameters

powershell
.\Split-HTML.ps1 -InputFile "C:\path\to\file.html" -ChunkCount 5

## Execution Policy

If you get a script execution error, allow it for the current session:

powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process

## Output

Output files are created in the same directory as the input file:


myfile_part1.html
myfile_part2.html
myfile_part3.html

## Parameters

| Parameter    | Type   | Default| Description                          |
|--------------|--------|--------------|--------------------------------------|
| `-InputFile` | string | (interactive)| Path to the input HTML file          |
| `-ChunkCount`| int    | (interactive, 3) | Number of output files (2–500)   |

## Notes & Limitations

- Input file must have an `.html` extension.
- Input and output encoding is UTF-8.
- Tag analysis is regex-based; highly non-standard HTML may produce imperfect results.
- Internal links are only updated when they reference an `id` that exists in a different part.
- For very large files, cut-point calculation may take a few seconds.

## Troubleshooting

| Problem | Solution |
|---|---|
| Garbled characters | Run `chcp 65001` to enable UTF-8 in the console |
| File not found | Check the full path and ensure the `.html` extension is present |
| Permission denied | Make sure you have write access to the output directory |

## License

Free for personal use and modification.
