# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a PowerShell utility project that provides a safe paste solution for Windows Terminal. The main deliverable is a single PowerShell function (`Set-TerminalPaste`) that configures Windows Terminal and PowerShell to eliminate paste warnings and provide classic console behavior with `>` continuation prompts for multi-line pastes.

## Architecture

### Core Components

- **Set-TerminalPaste.ps1**: Single-file PowerShell function that handles both Windows Terminal settings modification and PowerShell profile patching
- **README.md**: Comprehensive user documentation with usage examples and troubleshooting
- **tests/**: Pester test suite for validation and regression testing
- **docs/**: Development documentation and technical implementation details

### Key Technical Approach

1. **Windows Terminal Configuration**: Modifies `settings.json` to disable paste warnings and unbind `Ctrl+V` at terminal layer
2. **PowerShell Profile Integration**: Adds managed code blocks to PowerShell profiles to configure PSReadLine key handlers
3. **Safety-First Design**: Creates timestamped backups, validates JSON before/after edits, supports rollback
4. **Classic Console UX**: Uses `Insert() + AddLine()` approach to produce classic `>` continuation prompts instead of stacked prompts

### File Operation Patterns

- **JSONC Handling**: Reads JSON-with-comments but writes normalized JSON (expected behavior)
- **Idempotent Operations**: Managed code blocks with markers allow safe re-runs
- **Backup Strategy**: `.bak.yyyyMMdd-HHmmss-ffff` format with millisecond precision
- **Change Auditing**: Generates detailed change reports in `WindowsTerminal_SafePaste_Changes_*.txt`

## Development Practices

### Testing Approach
- Manual testing checklist documented in MEMORY.md:326-341
- Test both `-WhatIf` preview and actual application
- Verify paste behavior: no warnings, text lands in buffer, doesn't auto-execute
- Test rollback functionality

### Code Style
- Use approved PowerShell verbs and `[CmdletBinding(SupportsShouldProcess = $true)]`
- Prefer `Write-Information`, `Write-Verbose`, `Write-Warning` over `Write-Host`
- Include comprehensive error handling with meaningful messages
- Document real-world Windows Terminal usage scenarios and troubleshooting hints

### Documentation Requirements
- File headers with Purpose, Created/Modified dates
- Technical depth explaining "why" not just "what"
- Confidence-building language highlighting safety features
- Professional but engaging tone with occasional emoji usage

## Common Operations

### Running the Script
```powershell
# Preview changes (safe, no modifications)
Set-TerminalPaste -WhatIf

# Apply to most recent Terminal settings + current PowerShell profile
Set-TerminalPaste

# Apply to ALL Terminal installations and BOTH PowerShell profiles
Set-TerminalPaste -AllTerminalSettings -AllPowerShellProfiles

# Conservative mode (don't override existing keybindings)
Set-TerminalPaste -Conservative

# Rollback changes
Set-TerminalPaste -Rollback
```

### Script Usage Modes
1. **Paste into Console** (recommended): Copy entire .ps1 file, paste into PowerShell console, then run function
2. **Run as Script File**: Execute directly with `.\Set-TerminalPaste.ps1`

## Project Status

**Production Ready**: Tested and working as of 2025-12-29
- All critical bugs fixed
- Comprehensive error handling and user communication
- Handles both modern "actions" and legacy "keybindings" schemas
- Works with Windows Terminal Store apps and unpackaged installations
- Supports Windows PowerShell 5.1 and PowerShell 7+ profiles

## Key Limitations

### Multi-line Paste Rendering
Windows Terminal and classic console render multi-line input differently. This script solves the visual difference by using `Insert() + AddLine()` to produce classic `>` continuation prompts, but the editing experience still differs slightly from classic console (Escape clears one line at a time vs. entire input).

### JSONC Conversion
Settings files are converted from JSONC to normalized JSON (comments/formatting removed). This is expected and documented behavior - originals are preserved in timestamped backups.

## File Locations

### Windows Terminal Settings
- Store: `%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal*8wekyb3d8bbwe\LocalState\settings.json`
- Unpackaged: `%LOCALAPPDATA%\Microsoft\Windows Terminal\settings.json`

### PowerShell Profiles
- Windows PowerShell 5.1: `Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1`
- PowerShell 7+: `Documents\PowerShell\Microsoft.PowerShell_profile.ps1`