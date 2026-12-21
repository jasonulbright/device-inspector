#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Q-250: a window measurement that stops moving must fail with a message and must not hang the Pester run. Invoke-WpfSta stops a call
# when the STA code has made no layout pass for the stall limit. These tests use a short limit and scripts that open no window.
# They run in a session of their own and put the shared session of the Pester run back afterwards: a new STA session that
# opens a window after windows were closed in an earlier one hangs on the theme manager handlers of the closed windows.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The harness keeps the shared STA session in a global variable, and the test swaps it.')]
param ()

BeforeDiscovery {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed -and -not $env:SUITE_WINDOW_GUARD_REPORTED) { Write-Host ('Window tests skipped: {0}.' -f $script:WindowGuard.Reason) }
}

BeforeAll {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    $script:SharedSession = $global:HarnessSession
    $script:OwnSessions = New-Object System.Collections.Generic.List[object]
}

AfterAll {
    # Put the shared session back and close the sessions of these tests. A dropped session can still run its last sleep.
    foreach ($s in $script:OwnSessions) { try { $s.Dispose() } catch { $null = $_ } }
    if ($script:WindowGuard.Allowed) { $global:HarnessSession = $script:SharedSession; $global:HarnessStalled = $null }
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
        $global:HarnessSession = $null
        $script:OwnSessions.Add((Get-WpfSession))
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $message = $null
        try { Invoke-WpfSta -StallSeconds 2 -Script { Set-Progress 'sleeping step'; Start-Sleep -Seconds 10 } | Out-Null }
        catch { $message = $_.Exception.Message }
        $sw.Stop()
        $message | Should -Match 'stalled'
        $message | Should -Match 'sleeping step'
        $sw.Elapsed.TotalSeconds | Should -BeLessThan 9
        # The stalled session is dropped, so the next call runs in a new session.
        $global:HarnessSession | Should -BeNullOrEmpty
        # Later calls fail at once while the stall is recorded.
        { Invoke-WpfSta -StallSeconds 2 -Script { 1 } } | Should -Throw '*earlier window measurement stalled*'
        $global:HarnessStalled = $null
    }

    It 'lets a slow call finish while it keeps reporting progress' {
        $global:HarnessSession = $null
        $script:OwnSessions.Add((Get-WpfSession))
        $r = Invoke-WpfSta -StallSeconds 2 -Script { for ($i = 0; $i -lt 5; $i++) { Start-Sleep -Milliseconds 1000; Set-Progress ('pass ' + $i) }; 'done' }
        $r | Should -Be 'done'
    }
}
