BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\..\..\src\Modules\Input\KeyboardInput.psm1'
    Import-Module $modulePath -Force
}

AfterAll {
    Remove-Module -Name KeyboardInput -Force -ErrorAction SilentlyContinue
}

Describe 'Keyboard input safeguards' {
    It 'rejects an empty password before attempting keyboard input' {
        $emptyPassword = [System.Security.SecureString]::new()

        try {
            { Send-PAPassword -Password $emptyPassword } |
                Should -Throw '*password cannot be empty*'
        }
        finally {
            $emptyPassword.Dispose()
        }
    }
}
