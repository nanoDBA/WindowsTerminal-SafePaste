# Development Guidelines

## Overview
This document outlines development standards for the Windows Terminal Safe Paste utility project.

## Code Standards

### PowerShell Best Practices
- Use approved PowerShell verbs (`Get`, `Set`, `New`, `Remove`, etc.)
- Include `[CmdletBinding(SupportsShouldProcess = $true)]` for state-changing functions
- Support `-WhatIf` and `-Confirm` parameters for safe operation
- Use proper parameter validation with meaningful error messages
- Prefer `Write-Information`, `Write-Verbose`, and `Write-Warning` over `Write-Host`

### Error Handling
- Wrap risky operations in try/catch blocks
- Provide meaningful error messages that help users understand what went wrong
- Include context about what was being attempted when the error occurred
- Validate inputs before performing operations

### File Operations
- Create timestamped backups before modifying any files
- Validate file structure before and after modifications
- Use UTF-8 encoding without BOM for cross-platform compatibility
- Handle Windows file paths properly (use -LiteralPath when possible)

## Documentation Standards

### File Headers
Each script should begin with a comment header containing:
- **File**: The filename
- **Description**: Brief summary of the script's purpose
- **Purpose**: Detailed explanation of what the script accomplishes
- **Created**: Creation date
- **Modified**: Last modification date

### Code Comments
- Explain the "why" behind complex logic, not just the "what"
- Include warnings about potential side effects or limitations
- Document assumptions about the environment or prerequisites
- Add troubleshooting hints for common issues

### Function Documentation
- Use PowerShell comment-based help (`<# .SYNOPSIS .DESCRIPTION .EXAMPLE #>`)
- Include real-world usage examples
- Document all parameters with type information and valid values
- Explain any non-obvious behavior or limitations

## Testing Requirements

### Unit Testing
- Use Pester for automated testing
- Cover core functionality: JSON parsing, backup operations, keybinding management
- Test error conditions and edge cases
- Validate parameter combinations

### Integration Testing
- Test with real Windows Terminal installations
- Verify compatibility with both modern and legacy settings formats
- Test on both PowerShell 5.1 and PowerShell 7+
- Validate rollback functionality

### Manual Testing Checklist
1. Run with `-WhatIf` to preview changes
2. Apply changes and verify Terminal behavior
3. Test paste functionality with multi-line content
4. Verify keybinding behavior (Ctrl+V, Ctrl+Shift+V, Ctrl+Shift+A)
5. Test rollback to restore original settings

## Safety Guidelines

### Backup Strategy
- Always create backups before modifying user files
- Use timestamped backup names for uniqueness
- Validate that backups were created successfully
- Provide clear rollback instructions

### Validation
- Parse and validate JSON before and after modifications
- Check file permissions before attempting operations
- Verify that modified files still work with Windows Terminal
- Abort operations if validation fails

### User Communication
- Clearly explain what the script will do before doing it
- Warn about potentially destructive operations (like comment removal)
- Provide progress updates for long-running operations
- Include next steps and testing instructions in output

## Architecture Principles

### Idempotent Operations
- Scripts should be safe to run multiple times
- Use managed code blocks with markers for profile modifications
- Check current state before making changes
- Avoid creating duplicate configurations

### Minimal Dependencies
- Use only built-in PowerShell functionality where possible
- Avoid external modules or executables
- Handle missing optional components gracefully
- Work across different Windows configurations

### Cross-Version Compatibility
- Support both Windows PowerShell 5.1 and PowerShell 7+
- Handle different Windows Terminal versions and installation types
- Accommodate both old and new settings file formats
- Test on different Windows versions

## Release Management

### Version Control
- Use semantic versioning (MAJOR.MINOR.PATCH)
- Tag releases in Git
- Maintain CHANGELOG.md with user-facing changes
- Include upgrade/migration notes when needed

### Quality Gates
- All tests must pass
- Code review required for significant changes
- Manual testing on clean Windows installation
- Documentation updated for new features

### Security Considerations
- Never log or expose user credentials or sensitive data
- Validate all inputs to prevent injection attacks
- Handle file paths safely to prevent directory traversal
- Create backups in secure locations
