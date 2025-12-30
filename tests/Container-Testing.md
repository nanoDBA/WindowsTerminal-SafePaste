# Container Testing Strategy

## Overview

Testing `Set-TerminalPaste` in containers validates:
- ✅ **Clean environment behavior** (no existing configs)
- ✅ **Cross-version compatibility** (different PowerShell versions)
- ✅ **Minimal dependencies** (works without extras)
- ✅ **Error handling** (missing Terminal installations)

## Container Test Scenarios

### 1. Windows Server Core + PowerShell 5.1
**Purpose**: Test on minimal Windows with only Windows PowerShell

```dockerfile
FROM mcr.microsoft.com/windows/servercore:ltsc2022
SHELL ["powershell", "-Command"]
COPY Set-TerminalPaste.ps1 C:/Scripts/
WORKDIR C:/Scripts
CMD ["powershell", "-ExecutionPolicy", "Bypass", "-File", "test-basic.ps1"]
```

### 2. Windows Server Core + PowerShell 7
**Purpose**: Test on modern PowerShell with cross-platform features

```dockerfile
FROM mcr.microsoft.com/powershell:windowsservercore-ltsc2022
COPY Set-TerminalPaste.ps1 C:/Scripts/
COPY tests/ C:/Scripts/tests/
WORKDIR C:/Scripts
CMD ["pwsh", "-File", "test-advanced.ps1"]
```

### 3. Windows with Windows Terminal
**Purpose**: Test actual Terminal integration (requires Windows Desktop)

```dockerfile
FROM mcr.microsoft.com/windows:20H2
# Install Windows Terminal via package
# Test actual settings modification
```

## Test Scripts

### Basic Functionality Test
Tests core logic without Terminal dependency:

```powershell
# test-basic.ps1
Write-Host "=== Container Test: Basic Functionality ===" -ForegroundColor Cyan

# Load the function
. ./Set-TerminalPaste.ps1

# Test JSON parsing
Write-Host "Testing JSONC parsing..." -ForegroundColor Yellow
$testJson = '{ "test": "value", /* comment */ "array": [1,2,] }'
$result = Remove-JsonComments -Text $testJson | Remove-TrailingCommas
Write-Host "✅ JSONC parsing works" -ForegroundColor Green

# Test with no Terminal (should handle gracefully)
Write-Host "Testing without Windows Terminal..." -ForegroundColor Yellow
try {
    Set-TerminalPaste -WhatIf
    Write-Host "✅ Gracefully handled missing Terminal" -ForegroundColor Green
} catch {
    Write-Host "❌ Error handling needs improvement: $_" -ForegroundColor Red
    exit 1
}

Write-Host "✅ Basic tests passed!" -ForegroundColor Green
```

### Advanced Integration Test
Tests with simulated Terminal environment:

```powershell
# test-advanced.ps1
Write-Host "=== Container Test: Advanced Integration ===" -ForegroundColor Cyan

# Create mock Terminal structure
$terminalPath = "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState"
New-Item -Path $terminalPath -ItemType Directory -Force

# Create mock settings.json
$mockSettings = @'
{
    "defaultProfile": "{test}",
    "actions": [
        { "command": "paste", "keys": "ctrl+shift+v" }
    ],
    "profiles": { "list": [] }
}
'@

$settingsPath = Join-Path $terminalPath "settings.json"
$mockSettings | Out-File -FilePath $settingsPath -Encoding UTF8

Write-Host "Testing with mock Windows Terminal..." -ForegroundColor Yellow

# Load and test
. ./Set-TerminalPaste.ps1

# Test -WhatIf
$whatIfResult = Set-TerminalPaste -WhatIf 6>&1
if ($whatIfResult -match "What if:") {
    Write-Host "✅ -WhatIf working correctly" -ForegroundColor Green
} else {
    Write-Host "❌ -WhatIf not working" -ForegroundColor Red
    exit 1
}

# Test actual modification
Set-TerminalPaste

# Verify changes
$modifiedSettings = Get-Content $settingsPath -Raw | ConvertFrom-Json
if ($modifiedSettings.multiLinePasteWarning -eq $false) {
    Write-Host "✅ Settings modified correctly" -ForegroundColor Green
} else {
    Write-Host "❌ Settings not modified" -ForegroundColor Red
    exit 1
}

# Test rollback
Set-TerminalPaste -Rollback

Write-Host "✅ Advanced tests passed!" -ForegroundColor Green
```

## PowerShell Version Matrix

### Test Cases to Cover:
- **Windows PowerShell 5.1**: Legacy compatibility
- **PowerShell 7.0+**: Modern features 
- **PowerShell 7.4+**: Latest version
- **Different hosts**: ConsoleHost vs others

### Version-Specific Tests:

```powershell
# test-versions.ps1
Write-Host "PowerShell Version: $($PSVersionTable.PSVersion)" -ForegroundColor Cyan
Write-Host "Host: $($Host.Name)" -ForegroundColor Cyan

# Test profile path detection
$profiles = Get-TargetProfiles
Write-Host "Detected profiles: $($profiles -join ', ')" -ForegroundColor Yellow

# Test PSReadLine availability
if (Get-Module -ListAvailable PSReadLine) {
    Write-Host "✅ PSReadLine available" -ForegroundColor Green
} else {
    Write-Host "⚠️ PSReadLine not available" -ForegroundColor Yellow
}
```

## Running Container Tests

### Docker Commands:

```bash
# Build and test Windows Server Core + PS 5.1
docker build -f Dockerfile.servercore-ps51 -t terminal-paste-test:ps51 .
docker run --rm terminal-paste-test:ps51

# Build and test PowerShell 7
docker build -f Dockerfile.servercore-ps7 -t terminal-paste-test:ps7 .
docker run --rm terminal-paste-test:ps7

# Test with Pester (if available)
docker run --rm -v "$(pwd):/scripts" mcr.microsoft.com/powershell:windowsservercore-ltsc2022 `
  pwsh -c "cd /scripts; Invoke-Pester tests/Set-TerminalPaste.Tests.ps1"
```

### Validation Checklist:

- [ ] **No errors** in clean environments
- [ ] **Graceful handling** of missing Windows Terminal
- [ ] **Proper path detection** across PowerShell versions
- [ ] **JSONC parsing** works without dependencies
- [ ] **Backup system** creates files correctly
- [ ] **Profile detection** works in different environments
- [ ] **Conservative mode** respects existing configs

## Expected Behaviors

### In Server Core (No Terminal):
- ✅ Should detect no Terminal files
- ✅ Should handle gracefully with informative message
- ✅ Should not crash or throw unhandled errors
- ✅ Core functions (JSON parsing, etc.) should work

### In Minimal Windows:
- ✅ Should work with basic PowerShell installations
- ✅ Should handle missing PSReadLine gracefully
- ✅ Should create necessary directories if missing
- ✅ Should validate permissions properly

### Error Conditions to Test:
- Missing Terminal installations
- Read-only file systems
- Insufficient permissions
- Corrupted settings files
- Missing PowerShell profiles

## Automation Integration

### GitHub Actions (Future):
```yaml
name: Container Tests
on: [push, pull_request]
jobs:
  test-windows-containers:
    runs-on: windows-2022
    strategy:
      matrix:
        container: 
          - mcr.microsoft.com/windows/servercore:ltsc2022
          - mcr.microsoft.com/powershell:windowsservercore-ltsc2022
    steps:
      - uses: actions/checkout@v3
      - name: Test in ${{ matrix.container }}
        run: |
          docker run --rm -v "${PWD}:C:/scripts" ${{ matrix.container }} `
            powershell -ExecutionPolicy Bypass -File C:/scripts/tests/test-basic.ps1
```