# Changelog

All notable changes to Windows Terminal Safe Paste will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2025-12-29

### Added
- Initial release of Windows Terminal Safe Paste utility
- PowerShell function `Set-TerminalPaste` for configuring paste behavior
- Support for both Windows PowerShell 5.1 and PowerShell 7+
- Comprehensive backup and rollback system with timestamped files
- JSONC parsing support (JSON with comments and trailing commas)
- Support for both modern and legacy Windows Terminal settings formats
- Conservative mode to preserve existing user keybindings
- Comprehensive Pester test suite
- Enhanced keybinding handling for Ctrl+V, Ctrl+Shift+V, and Ctrl+Shift+A
- `-WhatIf` and `-Confirm` support for safe operation
- Detailed change reporting and audit trail

### Features
- **Paste Warning Removal**: Disables `multiLinePasteWarning` and `largePasteWarning`
- **Safe Paste Configuration**: Unbinds Ctrl+V from Terminal, configures PSReadLine
- **Classic Console UX**: Multi-line paste shows `>` continuation prompts
- **Backup Protection**: Automatic timestamped backups before any changes
- **Rollback Support**: Complete restoration from backups
- **Multiple Installations**: Supports Store and unpackaged Windows Terminal
- **Profile Integration**: Adds PSReadLine configuration to PowerShell profiles
- **Idempotent Operations**: Safe to run multiple times
- **Cross-Version Compatibility**: Works with different Windows Terminal versions

### Documentation
- Comprehensive README with usage examples and troubleshooting
- Technical implementation details and architecture documentation
- Development guidelines and contribution instructions
- MIT License for open source distribution

[Unreleased]: https://github.com/username/windows-terminal-safe-paste/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/username/windows-terminal-safe-paste/releases/tag/v1.0.0
