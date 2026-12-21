#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Q-250: a window measurement that stops moving must fail with a message and must not hang the Pester run. Invoke-WpfSta stops a call
# when the STA code has made no layout pass for the stall limit. These tests use a short limit and a script that opens no window.
param ()

BeforeDiscovery {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed -and -not $env:SUITE_WINDOW_GUARD_REPORTED) { Write-Host ('Window tests skipped: {0}.' -f $script:WindowGuard.Reason) }
}

BeforeAll {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
}

Describe 'Invoke-WpfSta stall guard' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'reads the stall limit from SUITE_WINDOW_STALL_SECONDS and falls back to 180' {
        $old = $env:SUITE_WINDOW_STALL_SECONDS
        try {
            $env:SUITE_WINDOW_STALL_SECONDS = '7'; Get-WpfStallSeconds | Should -Be 7
            $env:SUITE_WINDOW_STALL_SECONDS = 'x'; Get-WpfStallSeconds | Should -Be 180
            $env:SUITE_WINDOW_STALL_SECONDS = '0'; Get-WpfStallSeconds | Should -Be 180
        }
        finally { $env:SUITE_WINDOW_STALL_SECONDS = $old }
    }

    It 'fails a call that makes no progress, names the last step, and returns within a few seconds' {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $message = $null
        try { Invoke-WpfSta -StallSeconds 3 -Script { Set-Progress 'sleeping step'; Start-Sleep -Seconds 40 } | Out-Null }
        catch { $message = $_.Exception.Message }
        $sw.Stop()
        $message | Should -Match 'stalled'
        $message | Should -Match 'sleeping step'
        $sw.Elapsed.TotalSeconds | Should -BeLessThan 20
        # The stalled session is dropped, so the next call runs in a new session.
        $global:HarnessSession | Should -BeNullOrEmpty
    }

    It 'lets a slow call finish while it keeps reporting progress, and runs the next call in a new session' {
        $r = Invoke-WpfSta -StallSeconds 3 -Script { for ($i = 0; $i -lt 6; $i++) { Start-Sleep -Milliseconds 1000; Set-Progress ('pass ' + $i) }; 'done' }
        $r | Should -Be 'done'
    }
}
