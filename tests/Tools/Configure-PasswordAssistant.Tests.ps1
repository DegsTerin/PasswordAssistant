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
}
