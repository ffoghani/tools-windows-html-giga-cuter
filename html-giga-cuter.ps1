<#
.SYNOPSIS
    Splits a large HTML file into multiple smaller, valid HTML files.

.DESCRIPTION
    This script splits an HTML file into several parts while:
    - Keeping HTML structure valid
    - Avoiding cuts in the middle of tags
    - Updating internal links to point to the correct output files
    - Producing complete HTML documents for each part

.PARAMETER InputFile
    Path to the input HTML file.

.PARAMETER ChunkCount
    Number of output files (default: 3, range: 2-500).
#>

param(
    [Parameter(Mandatory=$false)]
    [string]$InputFile,

    [Parameter(Mandatory=$false)]
    [ValidateRange(2, 500)]
    [int]$ChunkCount = 0
)

# Display welcome banner
function Show-Banner {
    Write-Host "`n===========================================================" -ForegroundColor Cyan
    Write-Host "            HTML File Splitter" -ForegroundColor Cyan
    Write-Host "===========================================================`n" -ForegroundColor Cyan
}

# Prompt user for input with optional default value and validator
function Get-UserInput {
    param([string]$Prompt, [string]$Default, [scriptblock]$Validator)

    do {
        $userInput = Read-Host "$Prompt $(if($Default){"[$Default]"})"
        if ([string]::IsNullOrWhiteSpace($userInput)) { $userInput = $Default }

        if ($Validator) {
            $validationResult = & $Validator $userInput
            if ($validationResult -ne $true) {
                Write-Host "Error: $validationResult" -ForegroundColor Red
                continue
            }
        }
        return $userInput
    } while ($true)
}

# Extract currently open tags at a given point
function Get-OpenTags {
    param([string]$HtmlContent)

    $stack = New-Object System.Collections.Generic.Stack[string]
    $pattern = '<(/?)(\w+)[^>]*?(/?)>'

    $tagMatches = [regex]::Matches($HtmlContent, $pattern)

    foreach ($match in $tagMatches) {
        $isClosing = $match.Groups[1].Value -eq '/'
        $isSelfClosing = $match.Groups[3].Value -eq '/'
        $tagName = $match.Groups[2].Value.ToLower()

        # Void / self-closing tags don't need closing
        $voidTags = @('br', 'hr', 'img', 'input', 'meta', 'link', 'area', 'base', 'col', 'embed', 'param', 'source', 'track', 'wbr')

        if ($voidTags -contains $tagName -or $isSelfClosing) {
            continue
        }

        if ($isClosing) {
            if ($stack.Count -gt 0 -and $stack.Peek() -eq $tagName) {
                $stack.Pop() | Out-Null
            }
        } else {
            $stack.Push($tagName)
        }
    }

    return $stack.ToArray()
}

# Find a safe cut point near the target position (not inside a tag, lowest nesting depth)
function Find-SafeCutPoint {
    param(
        [string]$Content,
        [int]$TargetPosition
    )

    $searchRadius = 50000
    $bestPosition = $TargetPosition
    $minDepth = [int]::MaxValue

    for ($offset = 0; $offset -le $searchRadius; $offset += 1000) {
        foreach ($direction in @(-1, 1)) {
            $testPos = $TargetPosition + ($offset * $direction)

            if ($testPos -lt 0 -or $testPos -ge $Content.Length) { continue }

            # Skip if we're in the middle of a tag
            $beforePos = [Math]::Max(0, $testPos - 100)
            $afterPos = [Math]::Min($Content.Length, $testPos + 100)
            $context = $Content.Substring($beforePos, $afterPos - $beforePos)
            $posInContext = $testPos - $beforePos

            $lastOpenBracket = $context.LastIndexOf('<', $posInContext)
            $lastCloseBracket = $context.LastIndexOf('>', $posInContext)

            if ($lastOpenBracket -gt $lastCloseBracket) { continue }

            # Check nesting depth
            $beforeContent = $Content.Substring(0, $testPos)
            $openTags = Get-OpenTags -HtmlContent $beforeContent
            $depth = $openTags.Count

            if ($depth -lt $minDepth) {
                $minDepth = $depth
                $bestPosition = $testPos
                if ($depth -eq 0) { break }
            }
        }

        if ($minDepth -eq 0) { break }
    }

    return $bestPosition
}

# Extract all element IDs and their positions
function Get-AllIds {
    param([string]$Content)

    $ids = @{}
    $pattern = '\sid\s*=\s*[''"]([^''"]+)[''"]'
    $idMatches = [regex]::Matches($Content, $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

    foreach ($match in $idMatches) {
        $id = $match.Groups[1].Value
        $ids[$id] = $match.Index
    }

    return $ids
}

# Main splitting logic
function Split-HtmlFile {
    param(
        [string]$FilePath,
        [int]$Count
    )

    Write-Host "Reading file..." -ForegroundColor Yellow

    if (-not (Test-Path $FilePath)) {
        throw "File '$FilePath' not found!"
    }

    $content = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
    $fileSize = (Get-Item $FilePath).Length
    $fileSizeMB = [Math]::Round($fileSize / 1MB, 2)

    Write-Host "File size: $fileSizeMB MB" -ForegroundColor Green
    Write-Host "Character count: $($content.Length)" -ForegroundColor Green

    # Extract head and body
    $headMatch = [regex]::Match($content, '<head[^>]*>.*?</head>', [System.Text.RegularExpressions.RegexOptions]::Singleline -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    $bodyMatch = [regex]::Match($content, '<body[^>]*>(.*)</body>', [System.Text.RegularExpressions.RegexOptions]::Singleline -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

    $headContent = if ($headMatch.Success) { $headMatch.Value } else { "<head><meta charset='UTF-8'></head>" }
    $bodyContent = if ($bodyMatch.Success) { $bodyMatch.Groups[1].Value } else { $content }
    $bodyTag = if ($bodyMatch.Success) { $bodyMatch.Value.Substring(0, $bodyMatch.Value.IndexOf('>') + 1) } else { "<body>" }

    # Extract IDs
    Write-Host "`nAnalyzing internal links..." -ForegroundColor Yellow
    $allIds = Get-AllIds -Content $bodyContent
    Write-Host "IDs found: $($allIds.Count)" -ForegroundColor Green

    # Calculate cut points
    $chunkSize = [Math]::Ceiling($bodyContent.Length / $Count)
    $cutPoints = @(0)

    Write-Host "`nCalculating safe cut points..." -ForegroundColor Yellow

    for ($i = 1; $i -lt $Count; $i++) {
        $targetPos = $i * $chunkSize
        Write-Host "  Finding cut point $i of $($Count-1)..." -ForegroundColor Cyan
        $safeCutPoint = Find-SafeCutPoint -Content $bodyContent -TargetPosition $targetPos
        $cutPoints += $safeCutPoint
    }

    $cutPoints += $bodyContent.Length

    # Build output files
    $outputDir = [System.IO.Path]::GetDirectoryName($FilePath)
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($FilePath)

    Write-Host "`nGenerating output files..." -ForegroundColor Yellow

    for ($i = 0; $i -lt $Count; $i++) {
        $start = $cutPoints[$i]
        $end = $cutPoints[$i + 1]
        $chunkContent = $bodyContent.Substring($start, $end - $start)

        # Find open tags before this chunk
        $beforeContent = $bodyContent.Substring(0, $start)
        $openTags = Get-OpenTags -HtmlContent $beforeContent

        # Reopen and close unbalanced tags
        $openingTags = ""
        $closingTags = ""

        if ($openTags.Count -gt 0) {
            [array]::Reverse($openTags)
            foreach ($tag in $openTags) {
                $openingTags += "<$tag>"
            }
            [array]::Reverse($openTags)
            foreach ($tag in $openTags) {
                $closingTags = "</$tag>" + $closingTags
            }
        }

        # Build navigation menu
        $navLinks = "<div style='position:fixed;top:10px;left:10px;background:rgba(0,0,0,0.7);padding:10px;border-radius:5px;z-index:9999;'>"

        for ($j = 0; $j -lt $Count; $j++) {
            $linkText = "Part $($j + 1)"
            $linkFile = "${baseName}_part$($j + 1).html"

            if ($j -eq $i) {
                $navLinks += "<span style='color:#4CAF50;font-weight:bold;margin:0 5px;'>$linkText</span>"
            } else {
                $navLinks += "<a href='$linkFile' style='color:#2196F3;margin:0 5px;text-decoration:none;'>$linkText</a>"
            }
        }

        $navLinks += "</div>"

        # Update internal links pointing to IDs in other chunks
        $updatedChunk = $chunkContent
        foreach ($id in $allIds.Keys) {
            $idPosition = $allIds[$id]

            $targetChunk = -1
            for ($k = 0; $k -lt $Count; $k++) {
                if ($idPosition -ge $cutPoints[$k] -and $idPosition -lt $cutPoints[$k + 1]) {
                    $targetChunk = $k
                    break
                }
            }

            if ($targetChunk -ne -1 -and $targetChunk -ne $i) {
                $pattern = "(href\s*=\s*['""])#$id(['""])"
                $replacement = "`${1}${baseName}_part$($targetChunk + 1).html#$id`$2"
                $updatedChunk = [regex]::Replace($updatedChunk, $pattern, $replacement, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            }
        }

        # Assemble full HTML document
        $finalHtml = @"
<!DOCTYPE html>
<html>
$headContent
$bodyTag
$navLinks
$openingTags
$updatedChunk
$closingTags
</body>
</html>
"@

        $outputFile = Join-Path $outputDir "${baseName}_part$($i + 1).html"
        [System.IO.File]::WriteAllText($outputFile, $finalHtml, [System.Text.Encoding]::UTF8)

        $chunkSizeMB = [Math]::Round(([System.Text.Encoding]::UTF8.GetByteCount($finalHtml)) / 1MB, 2)
        Write-Host "  [OK] Part $($i + 1): ${baseName}_part$($i + 1).html ($chunkSizeMB MB)" -ForegroundColor Green
    }

    Write-Host "`nSplit completed successfully!" -ForegroundColor Green
    Write-Host "Output location: $outputDir`n" -ForegroundColor Cyan
}

# ---------- Main entry point ----------
try {
    Show-Banner

    # Always prompt for input file if not provided
    if (-not $InputFile) {
        $InputFile = Get-UserInput -Prompt "Enter the path to the HTML file" -Validator {
            param($path)
            if (-not (Test-Path $path)) { return "File not found!" }
            if ([System.IO.Path]::GetExtension($path) -ne ".html") { return "File must have a .html extension!" }
            return $true
        }
    }

    # Always prompt for chunk count if not provided
    if ($ChunkCount -lt 2) {
        $chunkInput = Get-UserInput -Prompt "Number of output files (2-500)" -Default "3" -Validator {
            param($num)
            $numInt = 0
            if (-not [int]::TryParse($num, [ref]$numInt)) { return "Please enter a number!" }
            if ($numInt -lt 2 -or $numInt -gt 500) { return "Value must be between 2 and 500!" }
            return $true
        }
        $ChunkCount = [int]$chunkInput
    }

    Split-HtmlFile -FilePath $InputFile -Count $ChunkCount

} catch {
    Write-Host "`n[ERROR] $_" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor DarkRed
}

Write-Host "Press Enter to exit..." -ForegroundColor Gray
Read-Host
