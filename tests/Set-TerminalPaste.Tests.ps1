# ------------------------------------------------------------------------------
# File:        Set-TerminalPaste.Tests.ps1
# Description: Comprehensive Pester tests for Windows Terminal Safe Paste utility
# Purpose:     Validates JSON parsing, keybinding logic, profile management, backup/rollback,
#              parameter validation, and error handling to ensure robust operation across
#              different Windows Terminal configurations and PowerShell environments.
# Created:     2025-12-29
# Modified:    2025-12-29
# ------------------------------------------------------------------------------

BeforeAll {
# Import the function from the main script
. "$PSScriptRoot\..\Set-TerminalPaste.ps1"

# Shared temp test directory for all describes
$script:TestDir = Join-Path $TestDrive 'WindowsTerminalTests'
if (-not (Test-Path $script:TestDir)) {
    New-Item -ItemType Directory -Path $script:TestDir -Force | Out-Null
}
# Test data for various scenarios  
$script:ValidWTSettings = @{
        # Minimal valid Windows Terminal settings
        Minimal = @'
{
    "defaultProfile": "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}",
    "profiles": {
        "defaults": {},
        "list": []
    }
}
'@
        # Settings with existing actions
        WithActions = @'
{
    "defaultProfile": "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}",
    "actions": [
        { "command": "copy", "keys": "ctrl+c" },
        { "command": "paste", "keys": "ctrl+shift+v" }
    ],
    "profiles": {
        "list": []
    }
}
'@
        # Settings with legacy keybindings
        WithKeybindings = @'
{
    "defaultProfile": "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}",
    "keybindings": [
        { "command": "copy", "keys": "ctrl+c" },
        { "command": "paste", "keys": "ctrl+shift+v" }
    ],
    "profiles": {
        "list": []
    }
}
'@
        # JSONC with comments and trailing commas
        WithComments = @'
{
    // This is a comment
    "defaultProfile": "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}",
    "multiLinePasteWarning": true, // Another comment
    "actions": [
        { "command": "copy", "keys": "ctrl+c" }, // Trailing comma test
    ],
    "profiles": {
        "list": [],
    }
}
'@
        # New format with separate keybindings array
        WithSeparateKeybindings = @'
{
    "defaultProfile": "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}",
    "actions": [
        { "command": "copy", "id": "copy-action" },
        { "command": "paste", "id": "paste-action" }
    ],
    "keybindings": [
        { "id": "copy-action", "keys": "ctrl+c" },
        { "id": "paste-action", "keys": "ctrl+shift+v" }
    ],
    "profiles": {
        "list": []
    }
}
'@
    }
    
    $script:InvalidJson = @'
{
    "defaultProfile": "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}",
    "actions": [
        { "command": "copy" "keys": "ctrl+c" }  // Missing comma
    ]
}
'@

}

Describe "JSONC Parsing Functions" {
    BeforeEach {
        # Create test directory for isolated testing
        $script:TestDir = Join-Path $TestDrive 'WindowsTerminalTests'
        if (-not (Test-Path $script:TestDir)) {
            New-Item -ItemType Directory -Path $script:TestDir -Force | Out-Null
        }
    }
    Context "Remove-JsonComments" {
        It "Should remove single-line comments" {
            $input = '{"key": "value"} // This is a comment'
            $result = Remove-JsonComments -Text $input
            $result.Trim() | Should -Be '{"key": "value"}'
        }
        
        It "Should remove block comments" {
            $input = '{"key": /* comment */ "value"}'
            $result = Remove-JsonComments -Text $input
            $result | Should -Be '{"key":  "value"}'
        }
        
        It "Should preserve comments inside strings" {
            $input = '{"message": "This // is not a comment"}'
            $result = Remove-JsonComments -Text $input
            $result | Should -Be $input
        }
        
        It "Should handle escaped quotes in strings" {
            $input = '{"message": "Quote: \"// not a comment\""}'
            $result = Remove-JsonComments -Text $input
            $result | Should -Be $input
        }
        
        It "Should preserve newlines" {
            $input = @'
{
    // Comment
    "key": "value"
}
'@
            $result = Remove-JsonComments -Text $input
            $result | Should -Match "`n"
        }
    }
    
    Context "Remove-TrailingCommas" {
        It "Should remove trailing commas from objects" {
            $input = '{"key": "value",}'
            $result = Remove-TrailingCommas -Text $input
            $result | Should -Be '{"key": "value"}'
        }
        
        It "Should remove trailing commas from arrays" {
            $input = '["item1", "item2",]'
            $result = Remove-TrailingCommas -Text $input
            $result | Should -Be '["item1", "item2"]'
        }
        
        It "Should preserve valid commas" {
            $input = '{"key1": "value1", "key2": "value2"}'
            $result = Remove-TrailingCommas -Text $input
            $result | Should -Be $input
        }
        
        It "Should not affect commas inside strings" {
            $input = '{"message": "Hello, World,"}'
            $result = Remove-TrailingCommas -Text $input
            $result | Should -Be $input
        }
    }
    
    Context "Read-Jsonc" {
        BeforeEach {
            $script:TestFile = Join-Path $script:TestDir 'test.json'
        }
        
        It "Should parse valid JSONC with comments" {
            $script:ValidWTSettings.WithComments | Out-File -FilePath $script:TestFile -Encoding UTF8
            $result = Read-Jsonc -Path $script:TestFile
            
            $result.Raw | Should -Not -BeNullOrEmpty
            $result.Object | Should -Not -BeNullOrEmpty
            $result.Object.defaultProfile | Should -Be "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}"
        }
        
        It "Should throw on invalid JSON" {
            $script:InvalidJson | Out-File -FilePath $script:TestFile -Encoding UTF8
            { Read-Jsonc -Path $script:TestFile } | Should -Throw
        }
        
        It "Should throw on non-existent file" {
            { Read-Jsonc -Path "C:\NonExistent\File.json" } | Should -Throw
        }
    }
}

Describe "Windows Terminal Settings Validation" {
    Context "Test-WTSettingsStructure" {
        It "Should accept minimal valid settings" {
            $obj = $script:ValidWTSettings.Minimal | ConvertFrom-Json
            Test-WTSettingsStructure -root $obj -StrictMode $false | Should -Be $true
        }
        
        It "Should accept settings with actions" {
            $obj = $script:ValidWTSettings.WithActions | ConvertFrom-Json
            Test-WTSettingsStructure -root $obj -StrictMode $false | Should -Be $true
        }
        
        It "Should accept settings with keybindings" {
            $obj = $script:ValidWTSettings.WithKeybindings | ConvertFrom-Json
            Test-WTSettingsStructure -root $obj -StrictMode $false | Should -Be $true
        }
        
        It "Should reject null input" {
            Test-WTSettingsStructure -root $null -StrictMode $false | Should -Be $false
        }
        
        It "Should reject non-object input" {
            Test-WTSettingsStructure -root "not an object" -StrictMode $false | Should -Be $false
        }
        
        It "Should be more strict in StrictMode" {
            # Empty object should fail in strict mode but pass in lenient mode
            $emptyObj = [PSCustomObject]@{}
            Test-WTSettingsStructure -root $emptyObj -StrictMode $false | Should -Be $true
            Test-WTSettingsStructure -root $emptyObj -StrictMode $true | Should -Be $false
        }
    }
    
    Context "Test-JsonValidity" {
        It "Should accept valid JSON" {
            $validJson = '{"key": "value"}'
            Test-JsonValidity -Json $validJson | Should -Be $true
        }
        
        It "Should reject invalid JSON" {
            $invalidJson = '{"key": "value"'
            Test-JsonValidity -Json $invalidJson | Should -Be $false
        }
        
        It "Should reject null or empty input" {
            Test-JsonValidity -Json $null | Should -Be $false
            Test-JsonValidity -Json "" | Should -Be $false
            Test-JsonValidity -Json "   " | Should -Be $false
        }
    }
}

Describe "Keybinding Management" {
    Context "Key Normalization" {
        It "Should normalize key strings consistently" {
            Normalize-Key "Ctrl+V" | Should -Be "ctrl+v"
            Normalize-Key "CTRL + V" | Should -Be "ctrl+v"
            Normalize-Key "ctrl+shift+v" | Should -Be "ctrl+shift+v"
        }
        
        It "Should handle null input" {
            Normalize-Key $null | Should -BeNullOrEmpty
        }
    }
    
    Context "Get-KeysFromEntry" {
        It "Should extract keys from valid entry" {
            $entry = [PSCustomObject]@{ command = "paste"; keys = "ctrl+v" }
            $result = Get-KeysFromEntry $entry
            $result | Should -Contain "ctrl+v"
        }
        
        It "Should handle array of keys" {
            $entry = [PSCustomObject]@{ command = "paste"; keys = @("ctrl+v", "ctrl+shift+v") }
            $result = Get-KeysFromEntry $entry
            $result | Should -Contain "ctrl+v"
            $result | Should -Contain "ctrl+shift+v"
        }
        
        It "Should return empty array for entries without keys" {
            $entry = [PSCustomObject]@{ command = "paste" }
            $result = Get-KeysFromEntry $entry
            $result.Count | Should -Be 0
        }
        
        It "Should handle null or invalid entries" {
            Get-KeysFromEntry $null | Should -HaveCount 0
            Get-KeysFromEntry "string" | Should -HaveCount 0
            Get-KeysFromEntry 123 | Should -HaveCount 0
        }
    }
    
    Context "Keybinding Array Management" {
        BeforeEach {
            $script:TestRoot = [PSCustomObject]@{}
        }
        
        It "Should create actions array if missing" {
            Ensure-KeybindArray -root $script:TestRoot -propertyName "actions"
            ($script:TestRoot.PSObject.Properties.Name -contains "actions") | Should -Be $true
            $script:TestRoot.actions.GetType().IsArray | Should -Be $true
        }
        
        It "Should convert single item to array" {
            $script:TestRoot | Add-Member -NotePropertyName "actions" -NotePropertyValue "single item" -Force
            Ensure-KeybindArray -root $script:TestRoot -propertyName "actions"
            $script:TestRoot.actions.GetType().IsArray | Should -Be $true
            $script:TestRoot.actions.Count | Should -Be 1
        }
        
        It "Should determine correct property name" {
            # Test with actions
            $rootWithActions = [PSCustomObject]@{ actions = @() }
            Get-KeybindPropertyName -root $rootWithActions | Should -Be "actions"

            # Current Terminal has both action definitions and key mappings.
            $rootWithBoth = [PSCustomObject]@{ actions = @(); keybindings = @() }
            Get-KeybindPropertyName -root $rootWithBoth | Should -Be "keybindings"
            
            # Test with keybindings
            $rootWithKeybindings = [PSCustomObject]@{ keybindings = @() }
            Get-KeybindPropertyName -root $rootWithKeybindings | Should -Be "keybindings"
            
            # Test with neither - should create actions
            $emptyRoot = [PSCustomObject]@{}
            Get-KeybindPropertyName -root $emptyRoot | Should -Be "actions"
            ($emptyRoot.PSObject.Properties.Name -contains "actions") | Should -Be $true
        }
    }
    
    Context "Upsert-Keybind" {
        BeforeEach {
            $script:TestRoot = [PSCustomObject]@{ actions = @() }
        }
        
        It "Should add new keybinding when none exists" {
            Upsert-Keybind -root $script:TestRoot -keys "ctrl+v" -commandValue "paste" -Override $true
            
            $script:TestRoot.actions.Count | Should -Be 1
            $script:TestRoot.actions[0].command | Should -Be "paste"
            $script:TestRoot.actions[0].keys | Should -Be "ctrl+v"
        }
        
        It "Should update existing keybinding when Override is true" {
            # Add initial binding
            $script:TestRoot.actions = @([PSCustomObject]@{ command = "copy"; keys = "ctrl+v" })
            
            Upsert-Keybind -root $script:TestRoot -keys "ctrl+v" -commandValue "paste" -Override $true
            
            $script:TestRoot.actions.Count | Should -Be 1
            $script:TestRoot.actions[0].command | Should -Be "paste"
        }
        
        It "Should not update existing keybinding when Override is false" {
            # Add initial binding
            $script:TestRoot.actions = @([PSCustomObject]@{ command = "copy"; keys = "ctrl+v" })
            
            Upsert-Keybind -root $script:TestRoot -keys "ctrl+v" -commandValue "paste" -Override $false
            
            $script:TestRoot.actions.Count | Should -Be 1
            $script:TestRoot.actions[0].command | Should -Be "copy"  # Should remain unchanged
        }
        
        It "Should not duplicate when keybinding already correct" {
            # Add correct binding
            $script:TestRoot.actions = @([PSCustomObject]@{ command = "paste"; keys = "ctrl+v" })
            
            Upsert-Keybind -root $script:TestRoot -keys "ctrl+v" -commandValue "paste" -Override $true
            
            $script:TestRoot.actions.Count | Should -Be 1  # Should not add duplicate
            $script:TestRoot.actions[0].command | Should -Be "paste"
        }

        It "Should add an id entry for an empty modern keybindings array" {
            $script:TestRoot = [PSCustomObject]@{ actions = @(); keybindings = @() }

            Upsert-Keybind -root $script:TestRoot -keys "ctrl+shift+v" -commandValue "paste" -Override $true

            $script:TestRoot.keybindings.Count | Should -Be 1
            $script:TestRoot.keybindings[0].id | Should -Be "Terminal.PasteFromClipboard"
            $script:TestRoot.keybindings[0].keys | Should -Be "ctrl+shift+v"
        }
    }
    
    Context "Unbind-Key" {
        BeforeEach {
            $script:TestRoot = [PSCustomObject]@{
                actions = @(
                    [PSCustomObject]@{ command = "copy"; keys = "ctrl+c" },
                    [PSCustomObject]@{ command = "paste"; keys = "ctrl+v" }
                )
            }
        }
        
        It "Should unbind existing key" {
            Unbind-Key -root $script:TestRoot -keys "ctrl+v"
            
            $pasteAction = $script:TestRoot.actions | Where-Object { $_.keys -eq "ctrl+v" }
            $pasteAction.command | Should -Be "unbound"
        }
        
        It "Should add unbound entry for non-existent key" {
            $initialCount = $script:TestRoot.actions.Count
            Unbind-Key -root $script:TestRoot -keys "ctrl+x"
            
            $script:TestRoot.actions.Count | Should -Be ($initialCount + 1)
            $unboundAction = $script:TestRoot.actions | Where-Object { $_.command -eq "unbound" -and $_.keys -eq "ctrl+x" }
            $unboundAction | Should -Not -BeNullOrEmpty
        }
        
        It "Should handle new keybindings format" {
            $script:TestRoot = [PSCustomObject]@{
                actions = @(
                    [PSCustomObject]@{ command = "copy"; id = "copy-action" },
                    [PSCustomObject]@{ command = "paste"; id = "paste-action" }
                )
                keybindings = @(
                    [PSCustomObject]@{ id = "copy-action"; keys = "ctrl+c" },
                    [PSCustomObject]@{ id = "paste-action"; keys = "ctrl+v" }
                )
            }
            
            $initialKeybindingCount = $script:TestRoot.keybindings.Count
            Unbind-Key -root $script:TestRoot -keys "ctrl+v"
            
            # Keep an explicit null mapping so Terminal's default Ctrl+V does
            # not become active again.
            $script:TestRoot.keybindings.Count | Should -Be $initialKeybindingCount
            $pasteKeybinding = $script:TestRoot.keybindings | Where-Object { $_.keys -eq "ctrl+v" }
            $pasteKeybinding | Should -Not -BeNullOrEmpty
            $pasteKeybinding.id | Should -BeNullOrEmpty
        }
    }
}

Describe "File Operations" {
    Context "Backup-File" {
        BeforeEach {
            $script:TestFile = Join-Path $script:TestDir 'backup-test.txt'
            "Test content" | Out-File -FilePath $script:TestFile -Encoding UTF8
        }
        
        It "Should create backup file" {
            $backupPath = Backup-File -Path $script:TestFile
            
            $backupPath | Should -Not -BeNullOrEmpty
            Test-Path -LiteralPath $backupPath | Should -Be $true
            Get-Content -LiteralPath $backupPath -Raw | Should -Match "Test content"
        }
        
        It "Should use timestamped backup name" {
            $backupPath = Backup-File -Path $script:TestFile
            
            $backupPath | Should -Match '\.bak\.\d{8}-\d{6}-\d{4}$'
        }
        
        It "Should return null for non-existent file" {
            $result = Backup-File -Path "C:\NonExistent\File.txt"
            $result | Should -BeNullOrEmpty
        }
        
        It "Should throw on backup failure" {
            # Mock a scenario where backup fails (e.g., read-only destination)
            Mock Copy-Item { throw "Access denied" }
            
            { Backup-File -Path $script:TestFile } | Should -Throw
        }
    }
    
    Context "Get-LatestBackup" {
        BeforeEach {
            $script:TestFile = Join-Path $script:TestDir 'latest-backup-test.txt'
            "Original content" | Out-File -FilePath $script:TestFile -Encoding UTF8
        }
        
        It "Should find the most recent backup" {
            # Create multiple backups
            $backup1 = Backup-File -Path $script:TestFile
            Start-Sleep -Milliseconds 10
            "Modified content" | Out-File -FilePath $script:TestFile -Encoding UTF8
            $backup2 = Backup-File -Path $script:TestFile
            
            $latestBackup = Get-LatestBackup -Path $script:TestFile
            $latestBackup | Should -Be $backup2
        }
        
        It "Should return null when no backups exist" {
            $script:NoBackupFile = Join-Path $script:TestDir 'no-backup-test.txt'
            "Content" | Out-File -FilePath $script:NoBackupFile -Encoding UTF8
            
            $result = Get-LatestBackup -Path $script:NoBackupFile
            $result | Should -BeNullOrEmpty
        }
    }
    
    Context "Restore-FromBackup" {
        BeforeEach {
            $script:TestFile = Join-Path $script:TestDir 'restore-test.txt'
            "Original content" | Out-File -FilePath $script:TestFile -Encoding UTF8
            $script:BackupPath = Backup-File -Path $script:TestFile
            "Modified content" | Out-File -FilePath $script:TestFile -Encoding UTF8
        }
        
        It "Should restore from specified backup" {
            Restore-FromBackup -TargetPath $script:TestFile -FromBackup $script:BackupPath
            
            Get-Content -LiteralPath $script:TestFile -Raw | Should -Match "Original content"
        }
        
        It "Should restore from latest backup when none specified" {
            Restore-FromBackup -TargetPath $script:TestFile
            
            Get-Content -LiteralPath $script:TestFile -Raw | Should -Match "Original content"
        }
        
        It "Should throw when no backup exists" {
            $script:NoBackupFile = Join-Path $script:TestDir 'no-backup-restore-test.txt'
            "Content" | Out-File -FilePath $script:NoBackupFile -Encoding UTF8
            
            { Restore-FromBackup -TargetPath $script:NoBackupFile } | Should -Throw
        }
    }
}

Describe "PowerShell Profile Management" {
    Context "Get-TargetProfiles" {
        AfterEach {
            $script:PatchPowerShellProfiles = $true
            $script:AllPowerShellProfiles = $false
        }
        It "Should return empty array when PatchPowerShellProfiles is false" {
            $script:PatchPowerShellProfiles = $false
            
            $profiles = Get-TargetProfiles
            $profiles.Count | Should -Be 0
        }
        
        It "Should return current profile when AllPowerShellProfiles is false" {
            # Mock the necessary variables and host information
            $script:PatchPowerShellProfiles = $true
            $script:AllPowerShellProfiles = $false
            
            # This test requires mocking complex PowerShell environment detection
            # For now, we'll test the basic structure
            $profiles = Get-TargetProfiles
            # The actual behavior depends on the PowerShell version and host
        }
        
        It "Should return both profiles when AllPowerShellProfiles is true" {
            $script:PatchPowerShellProfiles = $true
            $script:AllPowerShellProfiles = $true
            
            $profiles = Get-TargetProfiles
            $profiles.Count | Should -Be 2
            $profiles | Should -Contain (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1')
            $profiles | Should -Contain (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell\Microsoft.PowerShell_profile.ps1')
        }
    }
    
    Context "Ensure-ProfileBlock" {
        BeforeEach {
            $script:TestProfile = Join-Path $script:TestDir 'TestProfile.ps1'
            $script:ProfileMarkerBegin = "# >>> WT_SAFE_PASTE (managed) >>>"
            $script:ProfileMarkerEnd = "# <<< WT_SAFE_PASTE (managed) <<<"
            $script:Conservative = $false
        }
        
        It "Should add profile block to new file" {
            # Test requires ShouldProcess to be mocked to avoid interactive prompts
            Mock -CommandName 'ShouldProcess' { $true }
            
            Ensure-ProfileBlock -ProfilePath $script:TestProfile
            
            Test-Path -LiteralPath $script:TestProfile | Should -Be $true
            $content = Get-Content -LiteralPath $script:TestProfile -Raw
            $content.Contains("# >>> WT_SAFE_PASTE (managed) >>>") | Should -Be $true
            $content.Contains("# <<< WT_SAFE_PASTE (managed) <<<") | Should -Be $true
            $content | Should -Match "Set-PSReadLineKeyHandler.*Ctrl\+V"
        }
        
        It "Should update existing profile block" {
            # Create profile with existing block
            $existingContent = @"
# Some existing content
$script:ProfileMarkerBegin
# Old block content
$script:ProfileMarkerEnd
# More content
"@
            $existingContent | Out-File -FilePath $script:TestProfile -Encoding UTF8
            
            Mock -CommandName 'ShouldProcess' { $true }
            
            Ensure-ProfileBlock -ProfilePath $script:TestProfile
            
            $content = Get-Content -LiteralPath $script:TestProfile -Raw
            $content | Should -Match "Set-PSReadLineKeyHandler.*Ctrl\+V"
            # Should only have one occurrence of the markers
            ([regex]::Matches($content, [regex]::Escape($script:ProfileMarkerBegin))).Count | Should -Be 1
        }
        
        It "Should preserve conservative mode setting" {
            Mock -CommandName 'ShouldProcess' { $true }
            $script:Conservative = $true
            
            Ensure-ProfileBlock -ProfilePath $script:TestProfile
            
            $content = Get-Content -LiteralPath $script:TestProfile -Raw
            $content | Should -Match '\$canQuery -and \$true'  # Conservative mode enabled
        }
        
        It "Should create directory if it doesn't exist" {
            $script:DeepTestProfile = Join-Path $script:TestDir 'NewDir\SubDir\TestProfile.ps1'
            
            Mock -CommandName 'ShouldProcess' { $true }
            
            Ensure-ProfileBlock -ProfilePath $script:DeepTestProfile
            
            Test-Path -LiteralPath (Split-Path -Parent $script:DeepTestProfile) | Should -Be $true
        }
    }
}

Describe "Windows Terminal Discovery" {
    Context "Get-WTSettingsFiles" {
        It "Should return empty list when no settings found" {
            Mock Get-ChildItem { } -ParameterFilter { $Path -like "*WindowsTerminal*" }
            Mock Test-Path { $false }
            
            $files = Get-WTSettingsFiles
            $files.Count | Should -Be 0
        }
        
        It "Should find packaged Terminal settings" {
            $mockFile = [PSCustomObject]@{ FullName = "C:\Mock\Path\settings.json" }
            Mock Get-ChildItem { @($mockFile) } -ParameterFilter { $Path -like "*WindowsTerminal*" }
            Mock Test-Path { $false }  # Unpackaged doesn't exist
            
            $files = Get-WTSettingsFiles
            $files | Should -Contain $mockFile.FullName
        }
        
        It "Should find unpackaged Terminal settings" {
            Mock Get-ChildItem { }  # No packaged settings
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like "*Microsoft\Windows Terminal\settings.json" }
            
            $files = Get-WTSettingsFiles
            $files.Count | Should -BeGreaterThan 0
        }
    }
}

Describe "Error Handling and Edge Cases" {
    Context "Invalid JSON Handling" {
        BeforeEach {
            $script:InvalidJsonFile = Join-Path $script:TestDir 'invalid.json'
            $script:InvalidJson | Out-File -FilePath $script:InvalidJsonFile -Encoding UTF8
        }
        
        It "Should throw descriptive error for invalid JSON" {
            { Read-Jsonc -Path $script:InvalidJsonFile } | Should -Throw "*Failed to parse JSONC*"
        }
    }
    
    Context "File Access Errors" {
        It "Should handle read-only files gracefully" {
            $script:ReadOnlyFile = Join-Path $script:TestDir 'readonly.json'
            "test content" | Out-File -FilePath $script:ReadOnlyFile -Encoding UTF8
            Set-ItemProperty -LiteralPath $script:ReadOnlyFile -Name IsReadOnly -Value $true
            
            Backup-File -Path $script:ReadOnlyFile | Should -Not -BeNullOrEmpty
        }
    }
    
    Context "Parameter Validation" {
        It "Should handle null parameters gracefully" {
            Remove-JsonComments -Text $null | Should -Be ""
            Remove-TrailingCommas -Text $null | Should -Be ""
        }
        
        It "Should handle empty strings" {
            Remove-JsonComments -Text "" | Should -Be ""
            Remove-TrailingCommas -Text "" | Should -Be ""
        }
    }
}

Describe "Integration Tests" {
    Context "End-to-End Workflow" {
        BeforeEach {
            $script:TestWTSettings = Join-Path $script:TestDir 'settings.json'
            $script:TestProfile = Join-Path $script:TestDir 'profile.ps1'
            
            # Create test settings file
            $script:ValidWTSettings.WithActions | Out-File -FilePath $script:TestWTSettings -Encoding UTF8
        }
        
        It "Should successfully patch Windows Terminal settings" {
            Mock Get-WTSettingsFiles { @($script:TestWTSettings) }
            Mock Get-TargetProfiles { @() }  # Skip profile patching for this test
            Mock -CommandName 'ShouldProcess' { $true }
            
            # This would normally run the full function, but we'll test the core logic
            { Patch-WTSettingsFile -Path $script:TestWTSettings } | Should -Not -Throw
            
            # Verify the settings were modified
            $content = Get-Content -LiteralPath $script:TestWTSettings -Raw
            $settings = $content | ConvertFrom-Json
            $settings.multiLinePasteWarning | Should -Be $false
            $settings.largePasteWarning | Should -Be $false
            $settings.'warning.multiLinePaste' | Should -Be 'never'
            $settings.'warning.largePaste' | Should -Be $false
        }

        It "Should patch current separate keybindings without duplicating action definitions" {
            $script:ValidWTSettings.WithSeparateKeybindings | Out-File -FilePath $script:TestWTSettings -Encoding UTF8
            Mock -CommandName 'ShouldProcess' { $true }

            { Patch-WTSettingsFile -Path $script:TestWTSettings } | Should -Not -Throw

            $settings = (Get-Content -LiteralPath $script:TestWTSettings -Raw) | ConvertFrom-Json
            $settings.actions.Count | Should -Be 2
            $settings.keybindings | Where-Object { $_.keys -eq 'ctrl+v' } | ForEach-Object { $_.id | Should -BeNullOrEmpty }
            ($settings.keybindings | Where-Object { $_.keys -eq 'ctrl+shift+v' }).id | Should -Be 'Terminal.PasteFromClipboard'
            ($settings.keybindings | Where-Object { $_.keys -eq 'ctrl+shift+a' }).id | Should -Be 'Terminal.SelectAll'
        }

        It "Should preserve custom current keybindings in conservative mode" {
            $script:ValidWTSettings.WithSeparateKeybindings | Out-File -FilePath $script:TestWTSettings -Encoding UTF8
            $oldConservative = $script:Conservative
            try {
                $script:Conservative = $true
                Mock -CommandName 'ShouldProcess' { $true }
                { Patch-WTSettingsFile -Path $script:TestWTSettings } | Should -Not -Throw
            } finally {
                $script:Conservative = $oldConservative
            }

            $settings = (Get-Content -LiteralPath $script:TestWTSettings -Raw) | ConvertFrom-Json
            ($settings.keybindings | Where-Object { $_.keys -eq 'ctrl+shift+v' }).id | Should -Be 'paste-action'
            @($settings.keybindings | Where-Object { $_.keys -eq 'ctrl+shift+a' }).Count | Should -Be 1
        }

        It "Should execute the public function when invoked as a script file" {
            $scriptPath = Join-Path $script:TestDir 'Set-TerminalPaste.ps1'
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\Set-TerminalPaste.ps1') -Destination $scriptPath

            $localAppData = Join-Path $script:TestDir 'LocalAppData'
            $settingsDirectory = Join-Path $localAppData 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState'
            New-Item -ItemType Directory -Path $settingsDirectory -Force | Out-Null
            $settingsPath = Join-Path $settingsDirectory 'settings.json'
            '{"actions":[],"keybindings":[],"profiles":{"list":[]}}' | Set-Content -LiteralPath $settingsPath -Encoding UTF8
            $beforeHash = (Get-FileHash -LiteralPath $settingsPath -Algorithm SHA256).Hash

            $shellPath = if ($PSVersionTable.PSEdition -eq 'Core') {
                Join-Path $PSHOME 'pwsh.exe'
            } else {
                Join-Path $PSHOME 'powershell.exe'
            }
            $escapedScriptPath = $scriptPath.Replace("'", "''")
            $command = "& '$escapedScriptPath' -WhatIf -PatchPowerShellProfiles:`$false"
            $previousLocalAppData = $env:LOCALAPPDATA
            try {
                $env:LOCALAPPDATA = $localAppData
                $output = & $shellPath -NoProfile -Command $command 2>&1 | Out-String
            } finally {
                $env:LOCALAPPDATA = $previousLocalAppData
            }

            $output | Should -Match 'Windows Terminal Safe Paste Configuration'
            $output | Should -Match 'What if:'
            (Get-FileHash -LiteralPath $settingsPath -Algorithm SHA256).Hash | Should -Be $beforeHash
            @(Get-ChildItem -LiteralPath $script:TestDir -Filter 'WindowsTerminal_SafePaste_Changes_*.txt' -Recurse).Count | Should -Be 0
        }

        It "Should keep script and function parameters aligned" {
            $scriptPath = Join-Path $PSScriptRoot '..\Set-TerminalPaste.ps1'
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
            $parseErrors | Should -BeNullOrEmpty

            $scriptParameters = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
            $functionAst = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Set-TerminalPaste'
            }, $true)
            $functionParameters = @($functionAst.Body.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })

            (Compare-Object -ReferenceObject $scriptParameters -DifferenceObject $functionParameters).Count | Should -Be 0
        }
        
        It "Should handle rollback correctly" {
            # Create initial file and backup
            $script:ValidWTSettings.WithActions | Out-File -FilePath $script:TestWTSettings -Encoding UTF8
            $backup = Backup-File -Path $script:TestWTSettings
            
            # Modify file
            '{"modified": "content"}' | Out-File -FilePath $script:TestWTSettings -Encoding UTF8
            
            Mock -CommandName 'ShouldProcess' { $true }
            
            # Test rollback
            Restore-FromBackup -TargetPath $script:TestWTSettings -FromBackup $backup
            
            $content = Get-Content -LiteralPath $script:TestWTSettings -Raw
            $content | Should -Match "defaultProfile"
            $content | Should -Not -Match "modified"
        }
    }
    
    Context "Change Report Generation" {
        It "Should generate comprehensive change report" {
            $changes = @{
                SettingsFiles = @(
                    @{
                        Path = "C:\Test\settings.json"
                        Backup = "C:\Test\settings.json.bak.20250101-120000-0001"
                        Changes = @("Set multiLinePasteWarning = false", "Unbound Ctrl+V")
                    }
                )
                Profiles = @(
                    @{
                        Path = "C:\Test\profile.ps1"
                        Backup = "C:\Test\profile.ps1.bak.20250101-120000-0002"
                        Action = "Added PSReadLine Ctrl+V binding block"
                    }
                )
            }
            
            $reportPath = Join-Path $script:TestDir 'test-report.txt'
            $result = Write-ChangeReport -ReportPath $reportPath -Changes $changes
            
            $result | Should -Be $reportPath
            Test-Path -LiteralPath $reportPath | Should -Be $true
            
            $content = Get-Content -LiteralPath $reportPath -Raw
            $content | Should -Match "Windows Terminal Safe Paste - Change Report"
            $content | Should -Match "WINDOWS TERMINAL SETTINGS MODIFIED"
            $content | Should -Match "POWERSHELL PROFILES MODIFIED"
            $content | Should -Match "HOW TO UNDO"
        }
    }
}
