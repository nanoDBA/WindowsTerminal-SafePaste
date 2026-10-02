# ------------------------------------------------------------------------------
# MIT License
#
# Copyright (c) 2025
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.  IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
# ------------------------------------------------------------------------------

# These script parameters mirror Set-TerminalPaste so the file works both as
# a CLI entry point and as a dot-sourced function library. Keep them aligned;
# the Pester suite checks the two public parameter lists for drift.
[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='Medium')]
param(
  [switch] $AllTerminalSettings,
  [switch] $AllPowerShellProfiles,

  [switch] $Rollback,
  [string] $BackupFile,

  [switch] $Conservative,

  [bool] $DisablePasteWarnings      = $true,
  [bool] $UnbindCtrlVInTerminal     = $true,
  [bool] $EnsureCtrlShiftVPaste     = $true,
  [bool] $EnsureCtrlShiftASelectAll  = $true,

  [bool] $PatchPowerShellProfiles   = $true
)


# Script-scoped defaults so helpers can be used independently
[switch]$script:Conservative = $false
[switch]$script:Rollback = $false
$script:BackupFile = $null
$script:DisablePasteWarnings = $true
$script:UnbindCtrlVInTerminal = $true
$script:EnsureCtrlShiftVPaste = $true
$script:EnsureCtrlShiftASelectAll = $true
$script:PatchPowerShellProfiles = $true
[switch]$script:AllPowerShellProfiles = $false
$script:ProfileMarkerBegin = "# >>> WT_SAFE_PASTE (managed) >>>"
$script:ProfileMarkerEnd = "# <<< WT_SAFE_PASTE (managed) <<<"
$script:Cmdlet = $null
$script:ChangeLog = @{
  SettingsFiles = @()
  Profiles = @()
}

function ShouldProcess {
  param([string]$Target, [string]$Action)
  if ($script:Cmdlet -and $script:Cmdlet.PSObject.Methods.Name -contains 'ShouldProcess') {
    return $script:Cmdlet.ShouldProcess($Target, $Action)
  }
  return $true
}
# ----------------- helpers: file + backups -----------------

function Write-ChangeReport {
  param(
    [string]$ReportPath,
    [hashtable]$Changes
  )
  
  $report = New-Object System.Text.StringBuilder
  
  [void]$report.AppendLine("====================================================================")
  [void]$report.AppendLine(" Windows Terminal Safe Paste - Change Report")
  [void]$report.AppendLine("====================================================================")
  [void]$report.AppendLine("")
  [void]$report.AppendLine("Timestamp: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
  [void]$report.AppendLine("Script Version: 1.0")
  [void]$report.AppendLine("")
  
  if ($Changes.SettingsFiles) {
    [void]$report.AppendLine("WINDOWS TERMINAL SETTINGS MODIFIED:")
    [void]$report.AppendLine("--------------------------------------------------------------------")
    foreach ($item in $Changes.SettingsFiles) {
      [void]$report.AppendLine("")
      [void]$report.AppendLine("File: $($item.Path)")
      [void]$report.AppendLine("Backup: $($item.Backup)")
      [void]$report.AppendLine("")
      [void]$report.AppendLine("Changes applied:")
      foreach ($change in $item.Changes) {
        [void]$report.AppendLine("  * $change")
      }
    }
    [void]$report.AppendLine("")
  }
  
  if ($Changes.Profiles) {
    [void]$report.AppendLine("POWERSHELL PROFILES MODIFIED:")
    [void]$report.AppendLine("--------------------------------------------------------------------")
    foreach ($item in $Changes.Profiles) {
      [void]$report.AppendLine("")
      [void]$report.AppendLine("File: $($item.Path)")
      if ($item.Backup) {
        [void]$report.AppendLine("Backup: $($item.Backup)")
      }
      [void]$report.AppendLine("Action: $($item.Action)")
    }
    [void]$report.AppendLine("")
  }
  
  [void]$report.AppendLine("")
  [void]$report.AppendLine("HOW TO UNDO:")
  [void]$report.AppendLine("--------------------------------------------------------------------")
  [void]$report.AppendLine("Run this command to restore all files from backups:")
  [void]$report.AppendLine("")
  [void]$report.AppendLine("  .\Set-TerminalPaste.ps1 -Rollback")
  [void]$report.AppendLine("")
  [void]$report.AppendLine("Or manually restore individual files from the backup paths listed above.")
  [void]$report.AppendLine("")
  [void]$report.AppendLine("====================================================================")
  
  try {
    Write-Utf8NoBom -Path $ReportPath -Text $report.ToString()
    return $ReportPath
  } catch {
    Write-Warning "Could not write change report: $_"
    return $null
  }
}

function Write-Utf8NoBom {
  param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][string]$Text)
  $enc = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

function Backup-File {
  param([Parameter(Mandatory)][string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  
  # Use higher precision timestamp to avoid collisions
  $ts = (Get-Date).ToString('yyyyMMdd-HHmmss-ffff')
  $bak = "$Path.bak.$ts"
  
  try {
    Copy-Item -LiteralPath $Path -Destination $bak -Force -ErrorAction Stop
    if (-not (Test-Path -LiteralPath $bak)) {
      throw "Backup file was not created"
    }
    return $bak
  } catch {
    throw "Failed to create backup of '$Path' to '$bak': $_"
  }
}

function Get-LatestBackup {
  param([Parameter(Mandatory)][string]$Path)
  $dir  = Split-Path -Parent $Path
  $leaf = Split-Path -Leaf $Path
  Get-ChildItem -LiteralPath $dir -Filter "$leaf.bak.*" -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1 |
    ForEach-Object FullName
}

function Restore-FromBackup {
  param([Parameter(Mandatory)][string]$TargetPath,[string]$FromBackup)
  $src = $FromBackup
  if (-not $src) { $src = Get-LatestBackup -Path $TargetPath }
  if (-not $src -or -not (Test-Path -LiteralPath $src)) {
    throw "No backup found to restore for: $TargetPath"
  }
  if ((ShouldProcess -Target $TargetPath -Action "Restore from $src")) {
    Copy-Item -LiteralPath $src -Destination $TargetPath -Force
    Write-Information "RESTORED: $TargetPath" -InformationAction Continue
    Write-Information "  FROM:   $src" -InformationAction Continue
  }
}

# ----------------- helpers: JSONC parsing -----------------

function Remove-JsonComments {
  param([Parameter(Mandatory)][ValidateNotNull()][AllowEmptyString()][string]$Text)

  $sb = New-Object System.Text.StringBuilder
  $inString=$false; $escape=$false; $inLine=$false; $inBlock=$false

  for ($i=0; $i -lt $Text.Length; $i++) {
    $c = $Text[$i]

    if ($inLine) {
      if ($c -eq "`n" -or $c -eq "`r") {
        $inLine = $false
        if ($c -eq "`n") { [void]$sb.Append($c) }
        # Don't append `\r` here; if it's `\r\n`, the `\n` will be appended next iteration
        continue
      }
      continue
    }
    if ($inBlock) {
      if ($c -eq '*' -and ($i+1) -lt $Text.Length -and $Text[$i+1] -eq '/') { $inBlock=$false; $i++ }
      continue
    }
    if ($inString) {
      [void]$sb.Append($c)
      if ($escape) { $escape=$false; continue }
      if ($c -eq '\') { $escape=$true; continue }
      if ($c -eq '"') { $inString=$false }
      continue
    }

    if ($c -eq '"') { $inString=$true; [void]$sb.Append($c); continue }

    if ($c -eq '/' -and ($i+1) -lt $Text.Length) {
      $n = $Text[$i+1]
      if ($n -eq '/') { $inLine=$true; $i++; continue }
      if ($n -eq '*') { $inBlock=$true; $i++; continue }
    }

    [void]$sb.Append($c)
  }

  $sb.ToString()
}

function Remove-TrailingCommas {
  param([Parameter(Mandatory)][ValidateNotNull()][AllowEmptyString()][string]$Text)

  $sb = New-Object System.Text.StringBuilder
  $inString=$false; $escape=$false

  for ($i=0; $i -lt $Text.Length; $i++) {
    $c = $Text[$i]

    if ($inString) {
      [void]$sb.Append($c)
      if ($escape) { $escape=$false; continue }
      if ($c -eq '\') { $escape=$true; continue }
      if ($c -eq '"') { $inString=$false }
      continue
    }

    if ($c -eq '"') { $inString=$true; [void]$sb.Append($c); continue }

    if ($c -eq ',') {
      $j = $i + 1
      while ($j -lt $Text.Length -and [char]::IsWhiteSpace($Text[$j])) { $j++ }
      if ($j -lt $Text.Length -and ($Text[$j] -eq ']' -or $Text[$j] -eq '}')) { continue }
    }

    [void]$sb.Append($c)
  }

  $sb.ToString()
}

function Read-Jsonc {
  param([Parameter(Mandatory)][string]$Path)
  try {
    $raw = Get-Content -LiteralPath $Path -Raw
    $clean = Remove-TrailingCommas -Text (Remove-JsonComments -Text $raw)
    $parsed = $clean | ConvertFrom-Json
    if (-not $parsed) {
      throw "JSON parsing returned null"
    }
    [pscustomobject]@{
      Raw = $raw
      Object = $parsed
    }
  } catch {
    throw "Failed to parse JSONC from '$Path': $_"
  }
}

# ----------------- Windows Terminal discovery -----------------

function Get-WTSettingsFiles {
  $files = New-Object System.Collections.Generic.List[string]
  $local = $env:LOCALAPPDATA
  if (-not $local) { return $files }

  # Packaged (Stable/Preview/Canary variants)
  $glob = Join-Path $local 'Packages\Microsoft.WindowsTerminal*8wekyb3d8bbwe\LocalState\settings.json'
  Get-ChildItem -Path $glob -ErrorAction SilentlyContinue | ForEach-Object { $files.Add($_.FullName) }

  # Unpackaged (Scoop/Chocolatey/etc.)
  $unpackaged = Join-Path $local 'Microsoft\Windows Terminal\settings.json'
  if (Test-Path -LiteralPath $unpackaged) { $files.Add($unpackaged) }

  $files
}

# ----------------- Windows Terminal settings validation -----------------

function Test-WTSettingsStructure {
  param($root, [bool]$StrictMode = $false)
  
  if ($null -eq $root) { return $false }
  
  # Windows Terminal settings should be an object (PSCustomObject)
  if (-not ($root -is [PSCustomObject])) { 
    if ($StrictMode) { return $false }
    Write-Warning "Settings root is not a PSCustomObject. This is unusual."
    return $false
  }
  
  # Should have at least one of: actions, keybindings, profiles, schemes, or other common WT properties
  # This is a loose check - we're just ensuring it's not completely wrong
  $hasWTProperty = $false
  $commonProps = @('actions', 'keybindings', 'profiles', 'schemes', 'defaultProfile', 
                   'multiLinePasteWarning', 'largePasteWarning', 'defaultSettings')
  
  foreach ($prop in $commonProps) {
    if ($root.PSObject.Properties.Name -contains $prop) {
      $hasWTProperty = $true
      break
    }
  }
  
  if (-not $hasWTProperty) {
    # If it has no common properties, it might be a minimal/empty settings file
    if ($StrictMode) {
      # In strict mode (post-edit), this is suspicious
      return $false
    }
    # Pre-edit: Allow it but warn
    Write-Warning "Settings file does not contain typical Windows Terminal properties. It may be minimal or empty. Proceeding to add our settings."
  }
  
  # Validate actions/keybindings structure if they exist
  foreach ($propName in @('actions', 'keybindings')) {
    if ($root.PSObject.Properties.Name -contains $propName) {
      $propValue = $root.$propName
      if ($null -ne $propValue -and -not ($propValue -is [System.Array])) {
        Write-Warning "Property '$propName' exists but is not an array. This will cause issues."
        return $false
      }
      # Note: We don't validate individual entries too strictly - Windows Terminal may accept
      # various formats. We just ensure the top-level structure is correct.
    }
  }
  
  return $true
}

function Test-JsonValidity {
  param([string]$Json)
  
  if ([string]::IsNullOrWhiteSpace($Json)) {
    return $false
  }
  
  try {
    $null = $Json | ConvertFrom-Json -ErrorAction Stop
    return $true
  } catch {
    Write-Warning "JSON validation failed: $_"
    return $false
  }
}

# ----------------- Terminal keybinding patching (actions/keybindings) -----------------

function Normalize-Key([string]$k) {
  if ($null -eq $k) { return $null }
  ($k -replace '\s+','').ToLowerInvariant()
}

function Ensure-KeybindArray {
  param($root, [string]$propertyName)

  if ($null -eq $root.$propertyName) {
    $root | Add-Member -NotePropertyName $propertyName -NotePropertyValue @() -Force
  }
  if (-not ($root.$propertyName -is [System.Array])) {
    $root.$propertyName = @($root.$propertyName)
  }
}

function Get-KeybindPropertyName {
  param($root)
  # Current Windows Terminal keeps action definitions and key mappings in
  # separate collections.  Prefer the mapping collection whenever it exists;
  # otherwise we retain support for the older embedded-actions schema.
  if ($root.PSObject.Properties.Name -contains 'keybindings') { return 'keybindings' }
  if ($root.PSObject.Properties.Name -contains 'actions') { return 'actions' }
  # Create modern property if neither exists
  $root | Add-Member -NotePropertyName actions -NotePropertyValue @() -Force
  'actions'
}

function ConvertTo-TerminalActionId {
  param($commandValue)

  if ($commandValue -eq 'paste') { return 'Terminal.PasteFromClipboard' }
  if ($commandValue -eq 'selectAll') { return 'Terminal.SelectAll' }
  if ($commandValue -eq 'unbound') { return $null }
  return $commandValue
}

function Get-KeysFromEntry($entry) {
  # Handle various entry formats in Windows Terminal actions/keybindings
  # Entry might be: a PSCustomObject with 'keys', a string, or have no keys property
  if ($null -eq $entry) { return @() }
  
  # If entry is a string (shorthand format), it has no keys
  if ($entry -is [string]) { return @() }
  
  # If entry is not an object with properties, skip it
  if (-not ($entry -is [PSCustomObject])) { return @() }
  
  # Check if keys property exists
  if (-not ($entry.PSObject.Properties.Name -contains 'keys')) { return @() }
  
  $keys = $entry.keys
  if ($null -eq $keys) { return @() }
  if ($keys -is [System.Array]) { return @($keys | ForEach-Object { Normalize-Key $_ }) }
  return @(Normalize-Key $keys)
}

function Upsert-Keybind {
  param(
    $root,
    [string]$keys,
    $commandValue,
    [bool]$Override
  )

  $prop = Get-KeybindPropertyName -root $root
  Ensure-KeybindArray -root $root -propertyName $prop

  $want = Normalize-Key $keys
  $found = $false
  $alreadyCorrect = $false

  for ($i=0; $i -lt $root.$prop.Count; $i++) {
    $e = $root.$prop[$i]
    
    # Skip entries that aren't objects (some might be strings or null)
    if ($null -eq $e -or -not ($e -is [PSCustomObject])) { continue }
    
    $ekeys = Get-KeysFromEntry $e
    if ($ekeys -contains $want) {
      $found = $true
      # Check if it's already set to the desired value
      # Handle both newer 'id' format and older 'command' format
      $hasCommand = $e.PSObject.Properties.Name -contains 'command'
      $hasId = $e.PSObject.Properties.Name -contains 'id'
      
      $alreadyCorrect = $false
      if ($hasId) {
        # Newer format: convert command value to Terminal.* format if needed
        $targetId = ConvertTo-TerminalActionId $commandValue
        # Handle both null and empty string (JSON parsing converts null to empty string)
        $currentId = if ([string]::IsNullOrEmpty($e.id)) { $null } else { $e.id }
        $expectedId = $targetId
        $alreadyCorrect = ($currentId -eq $expectedId)
      } elseif ($hasCommand -and $e.command -is [string]) {
        # Older format: direct command comparison
        $alreadyCorrect = ($e.command -eq $commandValue)
      }
      
      if ($alreadyCorrect) {
        break
      }
      if ($Override) {
        # Prefer 'id' format if it exists, otherwise use 'command'
        if ($hasId) {
          $targetId = ConvertTo-TerminalActionId $commandValue
          $e.id = $targetId
        } elseif ($hasCommand) {
          $e.command = $commandValue
        } else {
          if ($prop -eq 'keybindings') {
            $e | Add-Member -NotePropertyName id -NotePropertyValue (ConvertTo-TerminalActionId $commandValue) -Force
          } else {
            # No existing format, add 'command' for backward compatibility
            $e | Add-Member -NotePropertyName command -NotePropertyValue $commandValue -Force
          }
        }
        if ($e.PSObject.Properties.Name -contains 'keys') {
          $e.keys = $keys
        } else {
          $e | Add-Member -NotePropertyName keys -NotePropertyValue $keys -Force
        }
        $root.$prop[$i] = $e
        break  # Updated first match, stop processing
      }
      # If not Override and not already correct, we found a binding but won't change it
      break
    }
  }

  if (-not $found -and -not $alreadyCorrect) {
    # Create new entry using appropriate format
    # Check if existing entries use 'id' format (newer) or 'command' format (older)
    $useIdFormat = ($prop -eq 'keybindings' -and ($root.PSObject.Properties.Name -contains 'actions'))
    foreach ($existingEntry in $root.$prop) {
      if ($null -ne $existingEntry -and ($existingEntry -is [PSCustomObject])) {
        if ($existingEntry.PSObject.Properties.Name -contains 'id') {
          $useIdFormat = $true
          break
        }
      }
    }
    
    if ($useIdFormat) {
      $newEntry = [pscustomobject]@{ id = (ConvertTo-TerminalActionId $commandValue); keys = $keys }
    } else {
      $newEntry = [pscustomobject]@{ command = $commandValue; keys = $keys }
    }
    
    $newArray = @($root.$prop) + $newEntry
    $root.$prop = $newArray
  }
}

function Unbind-Key {
  param($root,[string]$keys)

  $want = Normalize-Key $keys
  $touched = $false

  # Current Windows Terminal resolves defaults and custom actions through the
  # separate keybindings array.  Removing a matching mapping is not enough:
  # the default Ctrl+V binding would become active again.  Keep an explicit
  # null/unbound mapping in place instead.
  if ($root.PSObject.Properties.Name -contains 'keybindings') {
    Ensure-KeybindArray -root $root -propertyName 'keybindings'

    for ($i=0; $i -lt $root.keybindings.Count; $i++) {
      $e = $root.keybindings[$i]
      if ($null -eq $e -or -not ($e -is [PSCustomObject])) { continue }

      $ekeys = Get-KeysFromEntry $e
      if ($ekeys -contains $want) {
        if ($e.PSObject.Properties.Name -contains 'id') {
          $e.id = $null
        } elseif ($e.PSObject.Properties.Name -contains 'command') {
          $e.command = 'unbound'
        } else {
          $e | Add-Member -NotePropertyName id -NotePropertyValue $null -Force
        }
        if ($e.PSObject.Properties.Name -contains 'keys') {
          $e.keys = $keys
        } else {
          $e | Add-Member -NotePropertyName keys -NotePropertyValue $keys -Force
        }
        $root.keybindings[$i] = $e
        $touched = $true
      }
    }

    if (-not $touched) {
      $useIdFormat = ($root.PSObject.Properties.Name -contains 'actions')
      foreach ($existingEntry in $root.keybindings) {
        if ($null -ne $existingEntry -and ($existingEntry -is [PSCustomObject]) -and
            ($existingEntry.PSObject.Properties.Name -contains 'id')) {
          $useIdFormat = $true
          break
        }
      }

      if ($useIdFormat) {
        $newEntry = [pscustomobject]@{ id = $null; keys = $keys }
      } else {
        $newEntry = [pscustomobject]@{ command = 'unbound'; keys = $keys }
      }
      $root.keybindings = @($root.keybindings) + $newEntry
    }
    return
  }

  # Older Terminal versions embed key mappings in the actions collection.
  $prop = Get-KeybindPropertyName -root $root
  Ensure-KeybindArray -root $root -propertyName $prop

  for ($i=0; $i -lt $root.$prop.Count; $i++) {
    $e = $root.$prop[$i]
    
    # Skip entries that aren't objects (some might be strings or null)
    if ($null -eq $e -or -not ($e -is [PSCustomObject])) { continue }
    
    $ekeys = Get-KeysFromEntry $e
    if ($ekeys -contains $want) {
      # Handle both 'id' and 'command' formats for unbinding
      if ($e.PSObject.Properties.Name -contains 'id') {
        $e.id = $null  # Newer format: set id to null for unbound
      } elseif ($e.PSObject.Properties.Name -contains 'command') {
        $e.command = 'unbound'  # Older format: set command to 'unbound'
      } else {
        $e | Add-Member -NotePropertyName command -NotePropertyValue 'unbound' -Force
      }
      if ($e.PSObject.Properties.Name -contains 'keys') {
        $e.keys = $keys
      } else {
        $e | Add-Member -NotePropertyName keys -NotePropertyValue $keys -Force
      }
      $root.$prop[$i] = $e
      $touched = $true
      # Note: We continue the loop to unbind ALL matches (in case of duplicates)
    }
  }

  if (-not $touched) {
    # Check format for consistency with existing entries
    $useIdFormat = $false
    foreach ($existingEntry in $root.$prop) {
      if ($null -ne $existingEntry -and ($existingEntry -is [PSCustomObject])) {
        if ($existingEntry.PSObject.Properties.Name -contains 'id') {
          $useIdFormat = $true
          break
        }
      }
    }
    
    if ($useIdFormat) {
      $newEntry = [pscustomobject]@{ id = $null; keys = $keys }
    } else {
      $newEntry = [pscustomobject]@{ command = 'unbound'; keys = $keys }
    }
    
    $newArray = @($root.$prop) + $newEntry
    $root.$prop = $newArray
  }
}

function Patch-WTSettingsFile {
  param([Parameter(Mandatory)][string]$Path)

  if ($script:Rollback) {
    Restore-FromBackup -TargetPath $Path -FromBackup $script:BackupFile
    return
  }

  $read = Read-Jsonc -Path $Path
  $root = $read.Object

  if (-not $root) {
    throw "Failed to parse JSON from: $Path"
  }

  # Validate structure looks like Windows Terminal settings (lenient pre-edit check)
  # We warn but continue even if the file is minimal/unusual - we have backups
  if (-not (Test-WTSettingsStructure -root $root -StrictMode $false)) {
    Write-Warning "File '$Path' has structural issues, but we'll attempt to patch it anyway (backup will be created)."
  }

  $bak = $null
  if ((ShouldProcess -Target $Path -Action "Create backup before modifying")) {
    $bak = Backup-File -Path $Path
    Write-Information "NOTE: Settings will be written as normalized JSON (comments/formatting removed). Backup: $bak" -InformationAction Continue
  }

  # Track changes for report
  $changeList = @()

  if ($script:DisablePasteWarnings) {
    $root | Add-Member -NotePropertyName multiLinePasteWarning -NotePropertyValue $false -Force
    $root | Add-Member -NotePropertyName largePasteWarning     -NotePropertyValue $false -Force
    # Current Terminal versions use dotted warning keys; retain the legacy
    # names above for older versions that still read them.
    $root | Add-Member -NotePropertyName 'warning.multiLinePaste' -NotePropertyValue 'never' -Force
    $root | Add-Member -NotePropertyName 'warning.largePaste'     -NotePropertyValue $false -Force
    $changeList += "Set multiLinePasteWarning = false"
    $changeList += "Set largePasteWarning = false"
    $changeList += "Set warning.multiLinePaste = never"
    $changeList += "Set warning.largePaste = false"
  }

  if ($script:UnbindCtrlVInTerminal) {
    # Force Ctrl+V to pass through to the underlying app (PowerShell/PSReadLine).
    Unbind-Key -root $root -keys 'ctrl+v'
    $changeList += "Unbound Ctrl+V (passes to shell instead of Terminal)"
  }

  if ($script:EnsureCtrlShiftVPaste) {
    $override = -not $script:Conservative.IsPresent
    Upsert-Keybind -root $root -keys 'ctrl+shift+v' -commandValue 'paste' -Override:$override
    if ($override) {
      $changeList += "Set Ctrl+Shift+V to 'paste' command"
    } else {
      $changeList += "Ensured Ctrl+Shift+V is 'paste' (conservative mode)"
    }
  }

  if ($script:EnsureCtrlShiftASelectAll) {
    $override = -not $script:Conservative.IsPresent
    Upsert-Keybind -root $root -keys 'ctrl+shift+a' -commandValue 'selectAll' -Override:$override
    if ($override) {
      $changeList += "Set Ctrl+Shift+A to 'selectAll' command (select all text including scrollback)"
    } else {
      $changeList += "Ensured Ctrl+Shift+A is 'selectAll' (conservative mode)"
    }
  }

  $json = $root | ConvertTo-Json -Depth 100
  
  # Post-edit validation: STRICT checks - if OUR edits broke it, we must abort
  # This protects against bugs in our editing logic
  
  # 1. Validate JSON is syntactically valid
  if (-not (Test-JsonValidity -Json $json)) {
    Write-Error "Our edits produced invalid JSON. This is a bug in the script. Aborting to prevent corruption."
    if ($bak) { Write-Information "Backup preserved at: $bak" -InformationAction Continue }
    throw "Generated JSON is invalid. File NOT modified.$(if ($bak) { " Backup: $bak" })"
  }
  
  # 2. Round-trip test: ensure we can parse it back and structure is intact
  try {
    $roundTrip = $json | ConvertFrom-Json
    # Use strict mode here - if we broke the structure, abort
    if (-not (Test-WTSettingsStructure -root $roundTrip -StrictMode $true)) {
      Write-Error "Our edits broke the settings structure. This is a bug in the script. Aborting."
      if ($bak) { Write-Information "Backup preserved at: $bak" -InformationAction Continue }
      throw "Round-trip validation failed: our edits damaged the settings structure. File NOT modified."
    }
  } catch {
    Write-Error "Round-trip validation failed: $_"
    if ($bak) { Write-Information "Backup preserved at: $bak" -InformationAction Continue }
    throw "Cannot parse our generated JSON. This is a bug. File NOT modified.$(if ($bak) { " Backup: $bak" })"
  }
  
  if ((ShouldProcess -Target $Path -Action "Write updated settings.json (backup: $bak)")) {
    try {
      Write-Utf8NoBom -Path $Path -Text $json
      Write-Information "UPDATED: $Path" -InformationAction Continue
      if ($bak) { Write-Information "BACKUP:  $bak" -InformationAction Continue }
      
      # Log changes for report
      $script:ChangeLog.SettingsFiles += @{
        Path = $Path
        Backup = $bak
        Changes = $changeList
      }
    } catch {
      Write-Error "Failed to write settings file: $_"
      throw
    }
  }
}

# ----------------- PowerShell profile patching (PSReadLine safe paste) -----------------

$ProfileMarkerBegin = "# >>> WT_SAFE_PASTE (managed) >>>"
$ProfileMarkerEnd   = "# <<< WT_SAFE_PASTE (managed) <<<"

function Get-TargetProfiles {
  if (-not $script:PatchPowerShellProfiles) { return @() }

  $docs = [Environment]::GetFolderPath('MyDocuments')
  
  if (-not $script:AllPowerShellProfiles) {
    # $PROFILE variable is weird - can be string, object, or have NoteProperties
    # Use the simplest reliable approach: check if $Host.Name tells us which shell
    $profilePath = $null
    
    if ($Host.Name -eq 'ConsoleHost') {
      # Determine profile based on PowerShell version
      if ($PSVersionTable.PSVersion.Major -ge 6) {
        $profilePath = Join-Path $docs 'PowerShell\Microsoft.PowerShell_profile.ps1'
      } else {
        $profilePath = Join-Path $docs 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'
      }
    } else {
      # Non-ConsoleHost (ISE, VS Code, etc.) - try $PROFILE directly as string
      $profilePath = "$PROFILE"
    }
    
    if ([string]::IsNullOrWhiteSpace($profilePath)) {
      Write-Warning "Could not determine profile path. Use -AllPowerShellProfiles to specify profiles explicitly."
      return @()
    }
    return @($profilePath)
  }

  @(
    (Join-Path $docs 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
    (Join-Path $docs 'PowerShell\Microsoft.PowerShell_profile.ps1')
  )
}

function Ensure-ProfileBlock {
  param([Parameter(Mandatory)][string]$ProfilePath)

  if ($script:Rollback) {
    Restore-FromBackup -TargetPath $ProfilePath -FromBackup $script:BackupFile
    return
  }

  $dir = Split-Path -Parent $ProfilePath
  if (-not (Test-Path -LiteralPath $dir)) {
    if ((ShouldProcess -Target $dir -Action "Create directory")) {
      New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
  }

  $existing = if (Test-Path -LiteralPath $ProfilePath) { Get-Content -LiteralPath $ProfilePath -Raw } else { "" }
  
  $bak = $null
  if (Test-Path -LiteralPath $ProfilePath) {
    if ((ShouldProcess -Target $ProfilePath -Action "Create backup before modifying")) {
      $bak = Backup-File -Path $ProfilePath
    }
  }

  # Convert Conservative switch to PowerShell boolean literal for embedding in profile
  $conservativeValue = if ($script:Conservative.IsPresent) { '$true' } else { '$false' }

  $block = @"
$script:ProfileMarkerBegin
# Purpose: Ensure Ctrl+V uses PSReadLine paste with classic continuation prompts,
#          once Windows Terminal stops intercepting Ctrl+V.
# Notes:
# - Uses Insert() + AddLine() for classic '>' continuation style (like conhost)
# - Conservative mode won't override an existing Ctrl+V binding if it's already defined.
try {
  if (`$host.Name -eq 'ConsoleHost' -and (Get-Module -ListAvailable -Name PSReadLine)) {
    Import-Module PSReadLine -ErrorAction SilentlyContinue | Out-Null

    `$canQuery = Get-Command Get-PSReadLineKeyHandler -ErrorAction SilentlyContinue
    `$shouldSet = `$true
    # Conservative mode check: if $conservativeValue is $true, check for existing binding
    # If $conservativeValue is $false (default), this condition is always false and we skip the check
    if (`$canQuery -and $conservativeValue) {
      `$existing = Get-PSReadLineKeyHandler -Chord 'Ctrl+V' -ErrorAction SilentlyContinue
      if (`$existing -and `$existing.Function) {
        `$shouldSet = `$false  # Conservative: do not override existing binding
      }
    }
    if (`$shouldSet) {
      Set-PSReadLineKeyHandler -Chord 'Ctrl+V' -ScriptBlock {
        `$text = Get-Clipboard -Raw
        if (`$text) {
          `$lines = `$text -split '\r?\n'
          for (`$i = 0; `$i -lt `$lines.Count; `$i++) {
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert(`$lines[`$i])
            if (`$i -lt `$lines.Count - 1) {
              [Microsoft.PowerShell.PSConsoleReadLine]::AddLine()
            }
          }
        }
      } -ErrorAction SilentlyContinue
    }
  }
} catch { }
$script:ProfileMarkerEnd
"@

  $needsInsert = $true
  $out = $existing

  if ($existing -match [regex]::Escape($script:ProfileMarkerBegin) -and $existing -match [regex]::Escape($script:ProfileMarkerEnd)) {
    # Replace block in-place (idempotent)
    # Note: Non-greedy match (.*?) finds the FIRST matching pair of markers
    # If there are somehow multiple marker pairs, only the first is replaced
    $pattern = [regex]::Escape($script:ProfileMarkerBegin) + ".*?" + [regex]::Escape($script:ProfileMarkerEnd)
    $out = [regex]::Replace($existing, $pattern, $block, [System.Text.RegularExpressions.RegexOptions]::Singleline)
    $needsInsert = $false
  }

  if ($needsInsert) {
    if ($out.Length -gt 0 -and -not $out.EndsWith("`r`n")) { $out += "`r`n" }
    $out += $block
  }

  if ((ShouldProcess -Target $ProfilePath -Action "Write profile update (backup: $bak)")) {
    try {
      Write-Utf8NoBom -Path $ProfilePath -Text $out
      Write-Information "PROFILE UPDATED: $ProfilePath" -InformationAction Continue
      if ($bak) { Write-Information "  BACKUP:       $bak" -InformationAction Continue }
      
      # Log changes for report
      $action = if ($needsInsert) { "Added PSReadLine Ctrl+V binding block" } else { "Updated PSReadLine Ctrl+V binding block" }
      $script:ChangeLog.Profiles += @{
        Path = $ProfilePath
        Backup = $bak
        Action = $action
      }
    } catch {
      Write-Error "Failed to write profile file: $_"
      if ($bak) { Write-Information "Backup preserved at: $bak" -InformationAction Continue }
      throw
    }
  }
}



function Set-TerminalPaste {
<#
.SYNOPSIS
    Configures Windows Terminal and PowerShell for safe paste behavior with classic console UX.

.DESCRIPTION
    Transforms Windows Terminal's paste behavior to match classic console (conhost) experience:
    eliminates annoying paste warnings, unbinds Ctrl+V at the terminal layer so PSReadLine can
    handle it, and configures PSReadLine to use classic '>' continuation prompts for multi-line
    pastes.  Perfect for DBAs and developers who miss the old-school console feel! ÃƒÂ°Ã…Â¸Ã…Â½Ã‚Â¯

    This command executes a comprehensive configuration process:

    **Windows Terminal Configuration:**
    * Disables multiLinePasteWarning and largePasteWarning (no more annoying dialogs)
    * Unbinds Ctrl+V at the terminal layer (passes through to PowerShell/PSReadLine)
    * Ensures Ctrl+Shift+V remains available for terminal-level paste operations
    * Ensures Ctrl+Shift+A is bound to selectAll (select all text including scrollback)
    * Handles both modern "actions" schema and legacy "keybindings" schema
    * Supports multiple Windows Terminal installations (Stable, Preview, unpackaged)

    **PowerShell Profile Configuration:**
    * Adds PSReadLine key handler for Ctrl+V using Insert() + AddLine() approach
    * Produces classic '>' continuation prompts instead of stacked full prompts
    * Works with Windows PowerShell 5.1 and PowerShell 7+ profiles
    * Idempotent: safe to run multiple times (updates existing blocks in-place)

    **Safety Features:**
    * Creates timestamped backups before any modifications (.bak.yyyyMMdd-HHmmss-ffff)
    * Validates JSON structure before and after edits (aborts on corruption)
    * Supports -WhatIf for safe preview without changes
    * Generates detailed change reports for audit trail
    * Full rollback support via -Rollback parameter

    **Technical Notes:**
    * Reads JSONC (JSON with comments) and tolerates trailing commas
    * Writes normalized JSON (comments and formatting removed - this is expected)
    * Original files are preserved in timestamped backups
    * Works with Windows Terminal Store apps and unpackaged installations

    Use Test-DbaAvailabilityGroup... wait, wrong script! ÃƒÂ°Ã…Â¸Ã‹Å“Ã¢â‚¬Â¦  Just run with -WhatIf first
    to see what will be changed, then apply when ready.

.PARAMETER AllTerminalSettings
    Patch all detected Windows Terminal settings.json files instead of just the most recently
    modified one.  Useful when you have multiple Terminal installations (Stable + Preview)
    and want consistent configuration across all of them.

    Default behavior patches only the most recently modified settings.json file, which is
    typically the one in active use.

.PARAMETER AllPowerShellProfiles
    Patch both common PowerShell profile locations:
    * Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1 (Windows PowerShell 5.1)
    * Documents\PowerShell\Microsoft.PowerShell_profile.ps1 (PowerShell 7+)

    Default behavior patches only the current host's profile ($PROFILE.CurrentUserCurrentHost),
    which is determined by PowerShell version and host type.

    Use this when you want to ensure both Windows PowerShell and PowerShell 7+ have the
    safe paste configuration, even if you're currently running only one version.

.PARAMETER Rollback
    Restore files from their most recent backups, effectively undoing all changes made by
    this script.  The script automatically finds the latest .bak.* file for each modified
    file and restores it.

    Use -BackupFile to restore from a specific backup file instead of the latest.

    After rollback, restart Windows Terminal for changes to take effect.

.PARAMETER BackupFile
    Explicit backup file path to restore from when using -Rollback.  Only applies when
    -Rollback is specified.

    If not specified, the script automatically finds and restores from the most recent
    backup for each file.

.PARAMETER Conservative
    Conservative mode: do not override existing keybindings or PSReadLine handlers if they
    already exist and differ from our desired configuration.

    When enabled:
    * Will not override an existing Ctrl+Shift+V binding if it's already set to something
      other than 'paste'
    * Will not override an existing PSReadLine Ctrl+V binding if one is already configured

    Use this when you have custom keybindings you want to preserve, or when you're unsure
    if other scripts have already configured paste behavior.

.PARAMETER DisablePasteWarnings
    Controls whether paste warnings are disabled in Windows Terminal settings.  Default is
    $true.  Set to $false to skip this change (useful for testing or partial configuration).

.PARAMETER UnbindCtrlVInTerminal
    Controls whether Ctrl+V is unbound at the Windows Terminal layer.  Default is $true.
    Set to $false to skip this change (useful if you want to keep Terminal handling Ctrl+V).

.PARAMETER EnsureCtrlShiftVPaste
    Controls whether Ctrl+Shift+V is ensured to be bound to 'paste' command.  Default is
    $true.  Set to $false to skip this change.

.PARAMETER EnsureCtrlShiftASelectAll
    Controls whether Ctrl+Shift+A is ensured to be bound to 'selectAll' command.  Default is
    $true.  This enables selecting all text including scrollback buffer, which is useful for
    copying entire terminal session output.  Set to $false to skip this change.

.PARAMETER PatchPowerShellProfiles
    Controls whether PowerShell profiles are patched with PSReadLine configuration.  Default
    is $true.  Set to $false to skip profile patching (useful if you only want Terminal
    configuration changes).

.PARAMETER WhatIf
    Shows what would happen if the command were to run.  No actions are actually performed.
    Perfect for previewing changes before applying them.

.PARAMETER Confirm
    Prompts you for confirmation before executing any changing operations within the command.

.PARAMETER EnableException
    By default, when something goes wrong we try to catch it, interpret it and give you a
    friendly warning message.  This avoids overwhelming you with "sea of red" exceptions,
    but is inconvenient because it basically disables advanced scripting.

    Using this switch turns this "nice by default" feature off and enables you to catch
    exceptions with your own try/catch.

.NOTES
    Tags: WindowsTerminal, PowerShell, PSReadLine, Paste, Configuration

    Website: https://github.com/yourusername/wt-windows-terminal-safe-paste
    License: MIT

.EXAMPLE
    PS C:\> Set-TerminalPaste -WhatIf

    Preview what will be changed without actually modifying anything.  Shows which files
    will be patched and what changes will be made.  Perfect for first-time users who want
    to see what the script does before committing.

.EXAMPLE
    PS C:\> Set-TerminalPaste

    Apply safe paste configuration to the most recently modified Windows Terminal settings
    file and the current PowerShell host's profile.  This is the default, recommended
    approach for most users.

.EXAMPLE
    PS C:\> Set-TerminalPaste -AllTerminalSettings -AllPowerShellProfiles

    Apply safe paste configuration to ALL detected Windows Terminal installations (Stable,
    Preview, unpackaged) and BOTH PowerShell profile locations (Windows PowerShell 5.1
    and PowerShell 7+).  Use this when you want comprehensive coverage across all your
    Terminal and PowerShell installations.

.EXAMPLE
    PS C:\> Set-TerminalPaste -Conservative

    Apply safe paste configuration in conservative mode, which won't override existing
    keybindings or PSReadLine handlers.  Use this when you have custom configurations
    you want to preserve, or when you're unsure if other scripts have already configured
    paste behavior.

.EXAMPLE
    PS C:\> Set-TerminalPaste -Rollback

    Restore all modified files from their most recent backups, effectively undoing all
    changes made by this script.  The script automatically finds the latest .bak.* file
    for each file and restores it.  After rollback, restart Windows Terminal for changes
    to take effect.

.EXAMPLE
    PS C:\> Set-TerminalPaste -Rollback -AllTerminalSettings -AllPowerShellProfiles

    Restore all files from backups, including all Terminal settings files and both
    PowerShell profiles.  Use this when you applied changes with -AllTerminalSettings
    and -AllPowerShellProfiles and want to rollback everything.

.EXAMPLE
    PS C:\> Set-TerminalPaste -PatchPowerShellProfiles:$false

    Apply only Windows Terminal configuration changes, skipping PowerShell profile patching.
    Useful if you want to configure Terminal but handle PSReadLine configuration manually
    or through other means.

.EXAMPLE
    PS C:\> # Paste entire script into PowerShell console, then:
    PS C:\> Set-TerminalPaste -WhatIf
    PS C:\> Set-TerminalPaste

    The script is designed to be pasted directly into a PowerShell console session.  After
    pasting, the function is loaded into your session.  Run with -WhatIf first to preview,
    then run without parameters to apply changes.
#>

[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='Medium')]
param(
  [switch] $AllTerminalSettings,
  [switch] $AllPowerShellProfiles,

  [switch] $Rollback,
  [string] $BackupFile,

  [switch] $Conservative,

  [bool] $DisablePasteWarnings    = $true,
  [bool] $UnbindCtrlVInTerminal   = $true,
  [bool] $EnsureCtrlShiftVPaste   = $true,
  [bool] $EnsureCtrlShiftASelectAll = $true,

  [bool] $PatchPowerShellProfiles = $true
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$script:Cmdlet = $PSCmdlet
$script:Rollback = $Rollback
$script:BackupFile = $BackupFile
$script:Conservative = $Conservative
$script:DisablePasteWarnings = $DisablePasteWarnings
$script:UnbindCtrlVInTerminal = $UnbindCtrlVInTerminal
$script:EnsureCtrlShiftVPaste = $EnsureCtrlShiftVPaste
$script:EnsureCtrlShiftASelectAll = $EnsureCtrlShiftASelectAll
$script:PatchPowerShellProfiles = $PatchPowerShellProfiles
$script:AllPowerShellProfiles = $AllPowerShellProfiles
$script:ChangeLog = @{
  SettingsFiles = @()
  Profiles = @()
}
# ----------------- main -----------------

# Track changes for report
$script:ChangeLog = @{
  SettingsFiles = @()
  Profiles = @()
}

Write-Information "" -InformationAction Continue
Write-Information "===================================================================" -InformationAction Continue
Write-Information " Windows Terminal Safe Paste Configuration" -InformationAction Continue
Write-Information "===================================================================" -InformationAction Continue
Write-Information "" -InformationAction Continue

if ($Rollback) {
  Write-Information "ROLLBACK MODE: Restoring files from backups..." -InformationAction Continue
  Write-Information "" -InformationAction Continue
} else {
  Write-Information "This script will:" -InformationAction Continue
  Write-Information "  * Disable paste warnings in Windows Terminal" -InformationAction Continue
  Write-Information "  * Unbind Ctrl+V in Windows Terminal (pass to shell)" -InformationAction Continue
  Write-Information "  * Configure PSReadLine to handle Ctrl+V paste" -InformationAction Continue
  Write-Information "  * Create timestamped backups before any changes" -InformationAction Continue
  Write-Information "" -InformationAction Continue
  Write-Information "WARNING: Settings.json will lose comments/formatting (backed up)" -InformationAction Continue
  Write-Information "TIP: Close Windows Terminal Settings UI to avoid conflicts" -InformationAction Continue
  Write-Information "" -InformationAction Continue
}

# Discover files
$wtFiles = Get-WTSettingsFiles
$profiles = Get-TargetProfiles

# Show what will be modified
Write-Information "Files to be modified:" -InformationAction Continue

$wtFileCount = @($wtFiles).Count
if (-not $wtFiles -or $wtFileCount -eq 0) {
  Write-Information "  Windows Terminal: None found" -InformationAction Continue
  $targets = @()
} else {
  $targets = if ($AllTerminalSettings) {
    @($wtFiles)
  } else {
    # Sort by last write time to find most recently modified
    # Use .NET directly to avoid WhatIf affecting Get-Item
    $withTimes = @($wtFiles | ForEach-Object {
      $path = $_
      try {
        $lwt = [System.IO.File]::GetLastWriteTime($path)
        [pscustomobject]@{ Path = $path; LastWriteTime = $lwt }
      } catch {
        $null
      }
    } | Where-Object { $null -ne $_ })
    
    if ($withTimes.Count -gt 0) {
      $mostRecent = $withTimes | Sort-Object LastWriteTime -Descending | Select-Object -First 1
      @($mostRecent.Path)
    } else {
      @()
    }
  }
  
  Write-Information "  Windows Terminal settings:" -InformationAction Continue
  foreach ($f in $targets) {
    Write-Information "    - $f" -InformationAction Continue
  }
  if (-not $AllTerminalSettings -and $wtFileCount -gt 1) {
    Write-Information "    (Skipping $($wtFileCount - 1) other settings file(s) - use -AllTerminalSettings to patch all)" -InformationAction Continue
  }
}

$profileCount = @($profiles).Count
if ($profileCount -eq 0) {
  Write-Information "  PowerShell profiles: None (use -PatchPowerShellProfiles `$true)" -InformationAction Continue
} else {
  Write-Information "  PowerShell profiles:" -InformationAction Continue
  foreach ($p in $profiles) {
    Write-Information "    - $p" -InformationAction Continue
  }
}

Write-Information "" -InformationAction Continue
Write-Information "===================================================================" -InformationAction Continue
Write-Information "" -InformationAction Continue

# Proceed with modifications
$targetCount = @($targets).Count
if ($wtFiles -and $wtFileCount -gt 0 -and $targetCount -gt 0) {
  foreach ($f in $targets) {
    Patch-WTSettingsFile -Path $f
  }
}

foreach ($p in $profiles) {
  Ensure-ProfileBlock -ProfilePath $p
}

Write-Information "" -InformationAction Continue
Write-Information "===================================================================" -InformationAction Continue
Write-Information " [checkmark] Done" -InformationAction Continue
Write-Information "===================================================================" -InformationAction Continue
Write-Information "" -InformationAction Continue

if (-not $Rollback) {
  # Generate change report if any changes were made
  if ($script:ChangeLog.SettingsFiles.Count -gt 0 -or $script:ChangeLog.Profiles.Count -gt 0) {
    $ts = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $reportDir = Split-Path -Parent $PSCommandPath
    if (-not $reportDir) { $reportDir = Get-Location }
    $reportPath = Join-Path $reportDir "WindowsTerminal_SafePaste_Changes_$ts.txt"
    
    $reportFile = Write-ChangeReport -ReportPath $reportPath -Changes $script:ChangeLog
    if ($reportFile) {
      Write-Information "CHANGE REPORT SAVED:" -InformationAction Continue
      Write-Information "  $reportFile" -InformationAction Continue
      Write-Information "" -InformationAction Continue
    }
  }
  
  Write-Information "NEXT STEPS:" -InformationAction Continue
  Write-Information "  1. Restart Windows Terminal (close all instances)" -InformationAction Continue
  Write-Information "  2. Test Ctrl+V paste behavior in PowerShell" -InformationAction Continue
  Write-Information "" -InformationAction Continue
  Write-Information "IMPORTANT NOTES:" -InformationAction Continue
  Write-Information "  * Settings.json now contains normalized JSON (comments removed)" -InformationAction Continue
  Write-Information "  * Original files are preserved in .bak.* files" -InformationAction Continue
  Write-Information "  * Settings UI may rewrite settings.json if it was open during changes" -InformationAction Continue
  Write-Information "" -InformationAction Continue
  Write-Information "TO UNDO ALL CHANGES:" -InformationAction Continue
  Write-Information "  .\Set-TerminalPaste.ps1 -Rollback" -InformationAction Continue
  if ($AllTerminalSettings) {
    Write-Information "  (add -AllTerminalSettings to rollback all settings files)" -InformationAction Continue
  }
  if ($AllPowerShellProfiles) {
    Write-Information "  (add -AllPowerShellProfiles to rollback all profiles)" -InformationAction Continue
  }
} else {
  Write-Information "Files have been restored from backups." -InformationAction Continue
  Write-Information "Restart Windows Terminal for changes to take effect." -InformationAction Continue
}

Write-Information "" -InformationAction Continue

} # End of Set-TerminalPaste function

# A script file must invoke the public function explicitly.  Dot-sourcing and
# pasted/evaluated source are intentionally left side-effect free so callers
# can load the function and choose when to run it.
if ($PSCommandPath -and $MyInvocation.InvocationName -ne '.') {
  Set-TerminalPaste @PSBoundParameters
}

# ===================================================================
# USAGE EXAMPLES - Copy and paste these to run the function
# ===================================================================
#
# After pasting this script into PowerShell (or dot-sourcing it), use:
#
# 1. PREVIEW what will be changed (safe, no modifications):
#    Set-TerminalPaste -WhatIf
#
# 2. APPLY the fix (default - patches most recent settings + current profile):
#    Set-TerminalPaste
#
# 3. APPLY to ALL Terminal installations and BOTH PowerShell profiles:
#    Set-TerminalPaste -AllTerminalSettings -AllPowerShellProfiles
#
# 4. CONSERVATIVE mode (don't override existing bindings):
#    Set-TerminalPaste -Conservative
#
# 5. UNDO all changes (restore from backups):
#    Set-TerminalPaste -Rollback
#
# 6. UNDO with all settings/profiles:
#    Set-TerminalPaste -Rollback -AllTerminalSettings -AllPowerShellProfiles
#
# ===================================================================
# QUICK START:
#   1. Paste this entire file into PowerShell console, OR
#   2. Dot-source it: . .\Set-TerminalPaste.ps1
#   3. Then run: Set-TerminalPaste -WhatIf
#   4. Then run: Set-TerminalPaste
# ===================================================================
