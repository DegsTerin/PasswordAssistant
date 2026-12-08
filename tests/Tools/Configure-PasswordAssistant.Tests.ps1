Describe 'Profile launcher' {
    It 'starts each invocation in a child process and reads updates from the configured folder' {
        $setup = Join-Path $PSScriptRoot '../../tools/Configure-PasswordAssistant.ps1'
        $project = Join-Path $TestDrive "Bruno's test clone"
        $source = New-Item -ItemType Directory -Path (Join-Path $project 'src') -Force
        $entry = Join-Path $source.FullName 'PasswordAssistant.ps1'
        $PROFILE = Join-Path $TestDrive 'test-profile.ps1'
        Set-Content -LiteralPath $entry -Value 'param($Text) "$PID|first|$Text"'
        Set-Content -LiteralPath $PROFILE -Value @(
            '# BEGIN PasswordAssistant command'
            'function pwa { throw "Old launcher" }'
            '# END PasswordAssistant command'
        )
        & $setup -ProjectPath $project
        . $PROFILE

        $first = (pwa 'two words') -split '\|'
        $first[0] | Should -Not -Be $PID
        $first[1] | Should -Be 'first'
        $first[2] | Should -Be 'two words'

        Set-Content -LiteralPath $entry -Value '"$PID|updated"'
        $second = (pwa) -split '\|'
        $second[0] | Should -Not -Be $PID
        $second[1] | Should -Be 'updated'
    }

    It 'preserves unrelated content across repeated setup and launcher removal' {
        $setup = Join-Path $PSScriptRoot '../../tools/Configure-PasswordAssistant.ps1'
        $project = Join-Path $TestDrive 'fixture'
        $null = New-Item -ItemType Directory -Path "$project/src" -Force
        Set-Content -LiteralPath "$project/src/PasswordAssistant.ps1" -Value '# fixture'
        $PROFILE = Join-Path $TestDrive 'preserve.ps1'
        Set-Content -LiteralPath $PROFILE -Value '# unrelated content'
        & $setup -ProjectPath $project
        & $setup -ProjectPath $project
        ([regex]::Matches([IO.File]::ReadAllText($PROFILE), 'function pwa')).Count | Should -Be 1
        & $setup -ProjectPath $project -Remove
        $result = [IO.File]::ReadAllText($PROFILE)
        $result | Should -Match '# unrelated content'
        $result | Should -Not -Match 'function pwa'
    }

    It 'rejects an incomplete managed block without changing the profile' {
        $setup = Join-Path $PSScriptRoot '../../tools/Configure-PasswordAssistant.ps1'
        $project = Join-Path $TestDrive 'incomplete'
        $null = New-Item -ItemType Directory -Path "$project/src" -Force
        Set-Content -LiteralPath "$project/src/PasswordAssistant.ps1" -Value '# fixture'
        $PROFILE = Join-Path $TestDrive 'incomplete.ps1'
        [IO.File]::WriteAllText($PROFILE, '# BEGIN PasswordAssistant command')
        { & $setup -ProjectPath $project } | Should -Throw
        [IO.File]::ReadAllText($PROFILE) | Should -BeExactly '# BEGIN PasswordAssistant command'
    }
}
