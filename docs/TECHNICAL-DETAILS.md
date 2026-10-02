# Technical Details

## Problem Statement

Windows Terminal's default keybinding behavior can interfere with shell operations:

- **Ctrl+V** is intercepted by Terminal, showing paste warnings and executing multi-line content line-by-line
- Users expect classic console behavior where paste inserts text into the command buffer without auto-execution

## Solution Overview

This utility addresses the issues through a two-part approach:

### 1. Windows Terminal Configuration
- Disables paste warnings in both schemas (`warning.multiLinePaste: "never"`, `warning.largePaste: false`, plus legacy warning names)
- Unbinds Ctrl+V by setting its modern `keybindings` entry to `id: null` (or its legacy action to `command: "unbound"`)
- Preserves Ctrl+Shift+V for Terminal-level paste operations
- Ensures Ctrl+Shift+A selects all terminal text
- Supports both modern `actions`/`keybindings` format and legacy embedded-action formats

### 2. PowerShell Profile Integration
- Adds PSReadLine configuration to handle Ctrl+V paste
- Uses `Insert()` + `AddLine()` approach to produce classic `>` continuation prompts
- Creates managed code blocks with markers for idempotent updates
- Works with both Windows PowerShell 5.1 and PowerShell 7+

## File Format Handling

### JSONC Processing
Windows Terminal settings often use JSON with comments (JSONC). The utility:
- Parses JSONC by removing comments and trailing commas
- Writes normalized JSON (comments/formatting removed)
- Creates backups preserving the original JSONC format

### Settings Schema Compatibility
Handles multiple Windows Terminal configuration formats:
- **Modern format**: Separate `actions` and `keybindings` arrays
- **Legacy format**: Embedded `keys` properties in `actions`
- **Mixed format**: Both schemas present simultaneously

## Safety Mechanisms

### Backup System
- Creates timestamped backups (`.bak.yyyyMMdd-HHmmss-ffff`)
- Validates backup creation before proceeding
- Supports full rollback functionality
- Uses millisecond precision to avoid collisions

### Validation
- **Pre-edit**: Lenient validation with warnings but continues (we have backups)
- **Post-edit**: Strict validation that aborts on any structural damage
- **Round-trip testing**: Ensures generated JSON can be parsed back correctly

### Error Handling
- Comprehensive try/catch blocks around file operations
- Meaningful error messages with context
- Graceful handling of missing files or permissions issues
- Clear distinction between user errors and script bugs

## Key Functions

### JSON Processing
- `Remove-JsonComments`: Strips // and /* */ comments while preserving strings
- `Remove-TrailingCommas`: Removes trailing commas before closing brackets/braces
- `Read-Jsonc`: Combines comment removal with JSON parsing

### Keybinding Management
- `Normalize-Key`: Standardizes key chord formatting
- `Upsert-Keybind`: Adds or updates keybindings with override control
- `Unbind-Key`: Preserves an explicit null/unbound Ctrl+V mapping so Terminal defaults cannot return

### Profile Management
- `Get-TargetProfiles`: Identifies correct PowerShell profile paths
- `Ensure-ProfileBlock`: Adds/updates managed PSReadLine configuration blocks
- Supports conservative mode to avoid overriding existing keybindings

## Known Limitations

### Multi-line Paste Rendering
Windows Terminal renders multi-line input differently from classic console:
- **Windows Terminal**: Each line on separate row with stacked prompts
- **Classic Console**: Single wrapped line with inline `>>` markers
- **Our Solution**: Uses `Insert()` + `AddLine()` to produce classic `>` style

### JSONC Formatting Loss
- Original comments and formatting are removed during normalization
- This is expected behavior - originals preserved in backups
- Settings UI may rewrite files if open during script execution

## Architecture Decisions

### Why PowerShell Function Instead of Module
- Single-file deployment is simpler for users
- No module installation or import required
- Easy to paste into console for immediate use
- Self-contained with all dependencies included

### Why Managed Code Blocks
- Idempotent: safe to run multiple times
- Identifiable: clear markers for script-managed sections  
- Updatable: can modify existing blocks instead of appending
- Conservative: can respect existing user configurations

### Why Timestamped Backups
- Avoids overwriting previous backups
- Allows selective rollback to specific versions
- Provides audit trail of changes
- Uses high-precision timestamps to prevent collisions

## Testing Strategy

### Automated Tests
- JSONC parsing with comments and trailing commas
- Keybinding manipulation for modern separate arrays and legacy embedded actions
- Script-file entry point, conservative custom-binding preservation, and both warning schemas
- Backup and restore operations
- Parameter validation and error conditions

### Manual Verification
- Real Windows Terminal installations (Store and unpackaged)
- Multiple PowerShell versions (5.1 and 7+)
- Different settings file formats and configurations
- Rollback functionality with actual backups
