# Contributing to Windows Terminal Safe Paste

Thank you for your interest in contributing! This project helps Windows Terminal users achieve predictable paste behavior and shell-friendly keybindings.

## Getting Started

1. **Fork the repository** on GitHub
2. **Clone your fork** locally
3. **Create a branch** for your changes: `git checkout -b feature/your-feature-name`
4. **Make your changes** following our guidelines below
5. **Test thoroughly** using the included test suite
6. **Submit a pull request** with a clear description

## Development Guidelines

### Code Standards
- Follow PowerShell best practices and approved verbs
- Use `[CmdletBinding(SupportsShouldProcess = $true)]` for state-changing functions
- Include comprehensive error handling with try/catch blocks
- Add parameter validation and meaningful error messages
- Use `Write-Information`, `Write-Verbose`, and `Write-Warning` instead of `Write-Host`

### Testing Requirements
- **Run existing tests**: `Invoke-Pester tests/Set-TerminalPaste.Tests.ps1`
- **Test on real systems**: Verify functionality on actual Windows Terminal installations
- **Test edge cases**: Empty settings, different Terminal versions, both PowerShell 5.1 and 7+
- **Test rollback**: Ensure backup/restore functionality works correctly

### Documentation Standards
- Update README.md if adding new features or changing usage
- Include inline comments explaining complex logic
- Add parameter documentation with real-world examples
- Follow the documentation style in `docs/GUIDELINES.md`

## Common Development Tasks

### Running Tests
```powershell
# Install Pester 5+ if needed
Install-Module -Name Pester -Force -Scope CurrentUser -MinimumVersion 5.0

# Run the test suite
Invoke-Pester tests/Set-TerminalPaste.Tests.ps1 -Output Detailed
```

### Testing on Real Systems
```powershell
# Always test with -WhatIf first
.\Set-TerminalPaste.ps1 -WhatIf

# Apply changes
.\Set-TerminalPaste.ps1

# Test rollback
.\Set-TerminalPaste.ps1 -Rollback
```

### Code Review Checklist
- [ ] Function follows PowerShell naming conventions
- [ ] Includes comprehensive error handling
- [ ] Supports `-WhatIf` and `-Confirm` for state changes
- [ ] Creates backups before modifications
- [ ] Validates input and output data
- [ ] Includes meaningful progress/status output
- [ ] Documentation is updated
- [ ] Tests pass

## Pull Request Guidelines

### What to Include
- **Clear description** of what the PR does and why
- **Test results** showing the change works as expected
- **Screenshots** if the change affects user experience
- **Breaking changes** clearly marked and explained
- **Documentation updates** for new features

### What Not to Include
- Personal settings files (`settings.json`, `*.profile.ps1`)
- Backup files (`*.bak.*`)
- Generated change reports (`WindowsTerminal_SafePaste_Changes_*.txt`)
- Temporary test files

## Reporting Issues

### Bug Reports
Please include:
- Windows Terminal version and installation type (Store/unpackaged)
- PowerShell version (`$PSVersionTable`)
- Complete error messages
- Steps to reproduce the issue
- Your Terminal settings format (actions vs keybindings)

### Feature Requests
Please include:
- Clear description of the desired functionality
- Use case and why it would be helpful
- Any potential challenges or considerations
- Willingness to help implement

## Code Architecture

See `docs/CLAUDE.md` for detailed technical architecture and `docs/MEMORY.md` for implementation history and design decisions.

## Getting Help

- **Issues**: Use GitHub Issues for bugs and feature requests
- **Discussions**: Use GitHub Discussions for questions and ideas
- **Documentation**: Check `docs/` folder for technical details

Thank you for contributing! 🎉