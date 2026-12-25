#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Test blocks read the variables through the script scope.')]
param ()

# Fixture proof for the App-V 4.6 functions and the Intel AMT launchers (Q-267).
# Microsoft does not offer the App-V 4.6 client for download (MDOP, volume licensing only), and the lab has no
# Intel vPro hardware. The tests build the shape that the code reads and run the real code path on it:
#   App-V 4.6: a WMI namespace root\microsoft\appvirt\client with the classes Application and Package (compiled
#   from a MOF file), the cache registry key, and a stub program in place of sftmime.exe that records its command line.
#   Intel AMT: stub programs with the names KVMView.exe, AlarmExt.exe and MPSView.exe in the vPro folder.
# The tests need an elevated session for the WMI namespace and the registry key. Without it, or when the device
# already has the namespace, the key or the vPro folder, the tests that need them skip and change nothing.

BeforeDiscovery {
    $script:boolAdmin = ([System.Security.Principal.WindowsPrincipal][System.Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    $script:strCsc = Join-Path -Path $env:windir -ChildPath 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $script:boolCanBuild = Test-Path -LiteralPath $script:strCsc -PathType Leaf
    $script:boolNamespaceFree = $false
    try {
        $script:boolNamespaceFree = $null -eq (Get-CimInstance -Namespace 'root\microsoft' -ClassName '__Namespace' -Filter "Name = 'appvirt'" -ErrorAction Stop | Select-Object -First 1)
    } catch {
        $script:boolNamespaceFree = $false
    }
    $script:strKeyWow = 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\SoftGrid\4.5\Client\AppFS'
    $script:strKeyNative = 'HKLM:\SOFTWARE\Microsoft\SoftGrid\4.5\Client\AppFS'
    $script:boolKeysFree = -not ((Test-Path -LiteralPath $script:strKeyWow) -or (Test-Path -LiteralPath $script:strKeyNative) -or (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\SoftGrid') -or (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\SoftGrid'))
    $script:boolAppVReady = $script:boolAdmin -and $script:boolCanBuild -and $script:boolNamespaceFree -and $script:boolKeysFree
    $script:strVProFolder = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'vPro'
    $script:boolAmtReady = $script:boolCanBuild -and -not (Test-Path -LiteralPath $script:strVProFolder)
}

BeforeAll {
    $script:strRepository = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $script:strRepository -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
    $script:strFixtureRoot = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('di-q267-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $script:strFixtureRoot -Force

    function Invoke-Block {
        param([string]$BlockName, [object[]]$ArgumentList)
        InModuleScope DeviceInspectorCommon -Parameters @{ BlockName = $BlockName; ArgumentList = $ArgumentList } {
            param($BlockName, $ArgumentList)
            $objBlock = Get-Variable -Name $BlockName -Scope Script -ValueOnly
            & $objBlock @ArgumentList
        }
    }

    # Builds the stub program. It writes its own command line to args.log next to the program. A file exitcode.txt
    # sets the exit code. A file hang.txt makes it wait 60 seconds, so a test can check the time limit.
    function New-StubProgram {
        param([string]$Path)
        $strSource = Join-Path -Path $script:strFixtureRoot -ChildPath 'Stub.cs'
        $strCode = @'
using System;
using System.IO;
using System.Threading;
public static class Stub
{
    public static int Main(string[] args)
    {
        string strDirectory = AppDomain.CurrentDomain.BaseDirectory;
        File.AppendAllText(Path.Combine(strDirectory, "args.log"), Environment.CommandLine + Environment.NewLine);
        if (File.Exists(Path.Combine(strDirectory, "hang.txt"))) { Thread.Sleep(60000); }
        string strExit = Path.Combine(strDirectory, "exitcode.txt");
        if (File.Exists(strExit)) { return int.Parse(File.ReadAllText(strExit).Trim()); }
        return 0;
    }
}
'@
        Set-Content -LiteralPath $strSource -Value $strCode -Encoding ASCII
        $strDirectory = Split-Path -Path $Path -Parent
        $null = New-Item -ItemType Directory -Path $strDirectory -Force
        $strOutput = & $script:strCsc /nologo /target:exe ('/out:' + $Path) $strSource 2>&1
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw ('The stub program was not built: {0}' -f ($strOutput -join ' ')) }
    }

    function Get-StubLog {
        param([string]$Directory)
        $strLog = Join-Path -Path $Directory -ChildPath 'args.log'
        if (Test-Path -LiteralPath $strLog) { return @(Get-Content -LiteralPath $strLog) }
        @()
    }

    function Clear-StubState {
        param([string]$Directory)
        foreach ($strName in 'args.log', 'exitcode.txt', 'hang.txt') {
            Remove-Item -LiteralPath (Join-Path -Path $Directory -ChildPath $strName) -Force -ErrorAction SilentlyContinue
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
    if ($script:strFixtureRoot -and (Test-Path -LiteralPath $script:strFixtureRoot)) {
        Remove-Item -LiteralPath $script:strFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Intel AMT launchers on stub programs' -Skip:(-not $script:boolAmtReady) {
    BeforeAll {
        $script:strVPro = Join-Path -Path $script:strRepository -ChildPath 'vPro'
        foreach ($strProgram in 'KVMView.exe', 'AlarmExt.exe', 'MPSView.exe') {
            New-StubProgram -Path (Join-Path -Path $script:strVPro -ChildPath $strProgram)
        }
    }

    AfterAll {
        # The folder did not exist before the tests (the discovery step checked it), so the folder goes.
        if ($script:strVPro -and (Test-Path -LiteralPath $script:strVPro)) {
            Remove-Item -LiteralPath $script:strVPro -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    BeforeEach {
        Clear-StubState -Directory $script:strVPro
    }

    It 'finds <Program> in the vPro folder' -ForEach @(
        @{ Name = 'AmtKvm'; Program = 'KVMView.exe' }, @{ Name = 'AmtAlarm'; Program = 'AlarmExt.exe' }, @{ Name = 'AmtMpsView'; Program = 'MPSView.exe' }
    ) {
        $objPath = InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } { param($Name) Get-DeviceToolProgramPath -Name $Name }
        $objPath.Available | Should -BeTrue
        $objPath.Path | Should -Be (Join-Path -Path $script:strVPro -ChildPath $Program)
    }

    It 'starts <Program> with the device name as the only argument' -ForEach @(
        @{ Name = 'AmtKvm'; Program = 'KVMView.exe' }, @{ Name = 'AmtAlarm'; Program = 'AlarmExt.exe' }, @{ Name = 'AmtMpsView'; Program = 'MPSView.exe' }
    ) {
        $objResult = InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } { param($Name) Start-DeviceInspectorTool -Name $Name -ComputerName 'WS01' }
        $objResult.Succeeded | Should -BeTrue
        $objResult.DryRun | Should -BeFalse
        $arrLog = Get-StubLog -Directory $script:strVPro
        $arrLog.Count | Should -Be 1
        $arrLog[0] | Should -BeLike ('*' + $Program + '*-host WS01')
    }

    It 'starts nothing in a dry run and lists the command' {
        $objResult = InModuleScope DeviceInspectorCommon { Start-DeviceInspectorTool -Name AmtKvm -ComputerName 'WS01' -DryRun }
        $objResult.Succeeded | Should -BeTrue
        $objResult.DryRun | Should -BeTrue
        ($objResult.Steps -join ' ') | Should -BeLike '*KVMView.exe*-host WS01*'
        (Get-StubLog -Directory $script:strVPro).Count | Should -Be 0
    }

    It 'reports a tool that closes at once with its exit code' {
        Set-Content -LiteralPath (Join-Path -Path $script:strVPro -ChildPath 'exitcode.txt') -Value '5' -Encoding ASCII
        $objResult = InModuleScope DeviceInspectorCommon { Start-DeviceInspectorTool -Name AmtAlarm -ComputerName 'WS01' }
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -BeLike '*closed at once (exit code 5)*'
    }

    It 'starts nothing for a device name that could change the arguments' {
        InModuleScope DeviceInspectorCommon { { Start-DeviceInspectorTool -Name AmtKvm -ComputerName 'WS01 -x' } | Should -Throw }
        (Get-StubLog -Directory $script:strVPro).Count | Should -Be 0
    }
}

Describe 'Intel AMT launchers without the vPro tools' -Skip:(-not $script:boolAmtReady) {
    It 'refuses and starts nothing when the vPro folder has no tool' {
        $objResult = InModuleScope DeviceInspectorCommon { Start-DeviceInspectorTool -Name AmtKvm -ComputerName 'WS01' }
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -BeLike '*Put the Intel vPro tools in this folder*'
    }
}

Describe 'App-V 4.6 on a fixture of the client' -Skip:(-not $script:boolAppVReady) {
    BeforeAll {
        $script:strMof = Join-Path -Path $script:strFixtureRoot -ChildPath 'appvirt.mof'
        $strMof = @'
#pragma namespace("\\\\.\\root\\microsoft")
instance of __Namespace { Name = "appvirt"; };
#pragma namespace("\\\\.\\root\\microsoft\\appvirt")
instance of __Namespace { Name = "client"; };
#pragma namespace("\\\\.\\root\\microsoft\\appvirt\\client")
class Application
{
    [key] string Name;
    [key] string Version;
    string PackageGUID;
    boolean Loading;
    uint32 GlobalRunningCount;
    datetime LastLaunchOnSystem;
    string CachedOsdPath;
    string OriginalOsdPath;
};
class Package
{
    [key] string Name;
    [key] string Version;
    string PackageGUID;
    string SftPath;
    uint64 TotalSize;
    uint64 CachedSize;
    uint32 CachedPercentage;
    boolean InUse;
    boolean Locked;
};
instance of Application
{
    Name = "Viewer";
    Version = "1.0";
    PackageGUID = "11111111-2222-3333-4444-555555555555";
    Loading = FALSE;
    GlobalRunningCount = 2;
    LastLaunchOnSystem = "20261224120000.000000+000";
    CachedOsdPath = "C:\\ProgramData\\SoftGrid\\Viewer.osd";
    OriginalOsdPath = "\\\\server\\content\\Viewer.osd";
};
instance of Package
{
    Name = "Viewer";
    Version = "1";
    PackageGUID = "11111111-2222-3333-4444-555555555555";
    SftPath = "\\\\server\\content\\Viewer.sft";
    TotalSize = 1048576;
    CachedSize = 524288;
    CachedPercentage = 50;
    InUse = FALSE;
    Locked = FALSE;
};
'@
        Set-Content -LiteralPath $script:strMof -Value $strMof -Encoding ASCII
        $strOutput = & (Join-Path -Path $env:windir -ChildPath 'System32\wbem\mofcomp.exe') $script:strMof 2>&1
        if ($LASTEXITCODE -ne 0) { throw ('mofcomp failed: {0}' -f ($strOutput -join ' ')) }

        # The cache setting that the read block takes from the registry.
        $script:strKeyRoot = 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\SoftGrid'
        $null = New-Item -Path 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\SoftGrid\4.5\Client\AppFS' -Force
        Set-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\SoftGrid\4.5\Client\AppFS' -Name 'FileSize' -Value '6144'
        Set-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\SoftGrid\4.5\Client\AppFS' -Name 'DriveLetter' -Value 'D'

        # The program of the client. The block reads the Program Files folders, so they point to the fixture for this process.
        $script:strProgramFiles = Join-Path -Path $script:strFixtureRoot -ChildPath 'ProgramFiles'
        $script:strClientFolder = Join-Path -Path $script:strProgramFiles -ChildPath 'Microsoft Application Virtualization Client'
        New-StubProgram -Path (Join-Path -Path $script:strClientFolder -ChildPath 'sftmime.exe')
        $script:strSavedProgramFiles = $env:ProgramFiles
        $script:strSavedProgramFilesX86 = ${env:ProgramFiles(x86)}
        $env:ProgramFiles = $script:strProgramFiles
        ${env:ProgramFiles(x86)} = Join-Path -Path $script:strFixtureRoot -ChildPath 'NoProgramFilesX86'

        # The remote call runs the script block of the device in this process, against the fixture.
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
    }

    AfterAll {
        $env:ProgramFiles = $script:strSavedProgramFiles
        ${env:ProgramFiles(x86)} = $script:strSavedProgramFilesX86
        try {
            Get-CimInstance -Namespace 'root\microsoft' -ClassName '__Namespace' -Filter "Name = 'appvirt'" -ErrorAction Stop | Remove-CimInstance -ErrorAction Stop
        } catch {
            Write-Warning ('The fixture namespace was not removed: {0}' -f $_.Exception.Message)
        }
        # The discovery step found no SoftGrid key, so the key root and everything under it came from this block.
        if ($script:strKeyRoot -and (Test-Path -LiteralPath $script:strKeyRoot)) {
            Remove-Item -LiteralPath $script:strKeyRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    BeforeEach {
        Clear-StubState -Directory $script:strClientFolder
    }

    Context 'Read' {
        It 'reads the application, the package and the cache setting from the namespace' {
            $objResult = InModuleScope DeviceInspectorCommon { Get-DeviceInspectorAppV -ComputerName 'WS01' }
            @($objResult.Problems).Count | Should -Be 0
            $objResult.ComputerName | Should -Be 'WS01'
            $arrApplication = @($objResult.Items | Where-Object Kind -EQ 'Application')
            $arrApplication.Count | Should -Be 1
            $arrApplication[0].Name | Should -Be 'Viewer'
            $arrApplication[0].Version | Should -Be '1.0'
            $arrApplication[0].RunningCount | Should -Be 2
            $arrApplication[0].Loading | Should -BeFalse
            $arrApplication[0].CachedOsdPath | Should -Be 'C:\ProgramData\SoftGrid\Viewer.osd'
            $arrApplication[0].LastLaunch | Should -Not -BeNullOrEmpty
            $arrPackage = @($objResult.Items | Where-Object Kind -EQ 'Package')
            $arrPackage.Count | Should -Be 1
            $arrPackage[0].SftPath | Should -Be '\\server\content\Viewer.sft'
            $arrPackage[0].TotalSize | Should -Be 1048576
            $arrPackage[0].CachedPercentage | Should -Be 50
            $arrPackage[0].InUse | Should -BeFalse
            $arrCache = @($objResult.Items | Where-Object Kind -EQ 'Cache')
            $arrCache.Count | Should -Be 2
            ($arrCache | Where-Object Name -EQ 'Cache Size Value').Value | Should -Be '6144'
            ($arrCache | Where-Object Name -EQ 'Cache Drive').Value | Should -Be 'D'
        }
    }

    Context 'Action' {
        It 'lists the sftmime command of <Operation> in a dry run and starts nothing' -ForEach @(
            @{ Operation = 'Load'; Expected = 'LOAD APP:"Viewer 1.0"' }
            @{ Operation = 'Unload'; Expected = 'UNLOAD APP:"Viewer 1.0"' }
            @{ Operation = 'Repair'; Expected = 'REPAIR APP:"Viewer 1.0"' }
            @{ Operation = 'Delete'; Expected = 'DELETE APP:"Viewer 1.0"' }
        ) {
            $objResult = InModuleScope DeviceInspectorCommon -Parameters @{ Operation = $Operation } { param($Operation) Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation $Operation -Name 'Viewer' -Version '1.0' -DryRun }
            $objResult.Succeeded | Should -BeTrue
            $objResult.DryRun | Should -BeTrue
            ($objResult.Steps -join ' ') | Should -BeLike ('*Found the App-V application Viewer*' + $Expected + '*')
            (Get-StubLog -Directory $script:strClientFolder).Count | Should -Be 0
        }

        It 'runs sftmime.exe with the command of <Operation> for the application' -ForEach @(
            @{ Operation = 'Load'; Expected = 'LOAD APP:"Viewer 1.0"' }
            @{ Operation = 'Unload'; Expected = 'UNLOAD APP:"Viewer 1.0"' }
            @{ Operation = 'Repair'; Expected = 'REPAIR APP:"Viewer 1.0"' }
            @{ Operation = 'Delete'; Expected = 'DELETE APP:"Viewer 1.0"' }
        ) {
            $objResult = InModuleScope DeviceInspectorCommon -Parameters @{ Operation = $Operation } { param($Operation) Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation $Operation -Name 'Viewer' -Version '1.0' }
            $objResult.Succeeded | Should -BeTrue
            $objResult.DryRun | Should -BeFalse
            ($objResult.Steps -join ' ') | Should -BeLike '*ended with exit code 0*'
            $arrLog = Get-StubLog -Directory $script:strClientFolder
            $arrLog.Count | Should -Be 1
            $arrLog[0] | Should -BeLike ('*sftmime.exe* ' + $Expected)
        }

        It 'deletes a package with the global switch' {
            $objResult = InModuleScope DeviceInspectorCommon { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Package -Operation Delete -Name 'Viewer' }
            $objResult.Succeeded | Should -BeTrue
            (Get-StubLog -Directory $script:strClientFolder)[0] | Should -BeLike '*DELETE PACKAGE:"Viewer" /global'
        }

        It 'refuses a repair of a package and starts nothing' {
            $objResult = InModuleScope DeviceInspectorCommon { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Package -Operation Repair -Name 'Viewer' }
            $objResult.Succeeded | Should -BeFalse
            (Get-StubLog -Directory $script:strClientFolder).Count | Should -Be 0
        }

        It 'reports the exit code of a failed sftmime.exe' {
            Set-Content -LiteralPath (Join-Path -Path $script:strClientFolder -ChildPath 'exitcode.txt') -Value '3' -Encoding ASCII
            $objResult = InModuleScope DeviceInspectorCommon { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation Load -Name 'Viewer' -Version '1.0' }
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*failed with exit code 3*'
        }

        It 'refuses an item that the namespace does not list and starts nothing' {
            $objResult = InModuleScope DeviceInspectorCommon { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation Load -Name 'Other' -Version '1.0' }
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*no App-V application*'
            (Get-StubLog -Directory $script:strClientFolder).Count | Should -Be 0
        }

        It 'refuses an application with another version and starts nothing' {
            $objResult = InModuleScope DeviceInspectorCommon { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation Load -Name 'Viewer' -Version '2.0' }
            $objResult.Succeeded | Should -BeFalse
            (Get-StubLog -Directory $script:strClientFolder).Count | Should -Be 0
        }

        It 'refuses a name with a quote and starts nothing' {
            $objResult = InModuleScope DeviceInspectorCommon { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation Load -Name 'Viewer" /x' -Version '1.0' }
            $objResult.Succeeded | Should -BeFalse
            (Get-StubLog -Directory $script:strClientFolder).Count | Should -Be 0
        }

        It 'stops sftmime.exe that does not end within the time limit' {
            Set-Content -LiteralPath (Join-Path -Path $script:strClientFolder -ChildPath 'hang.txt') -Value 'x' -Encoding ASCII
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($false, 'Application', 'Load', 'Viewer', '1.0', 2)
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*did not end within 2 seconds*'
            $strProgram = Join-Path -Path $script:strClientFolder -ChildPath 'sftmime.exe'
            Start-Sleep -Milliseconds 500
            @(Get-Process -Name 'sftmime' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $strProgram }).Count | Should -Be 0
        }

        It 'refuses when sftmime.exe is not on the device' {
            $env:ProgramFiles = Join-Path -Path $script:strFixtureRoot -ChildPath 'NoProgramFiles'
            try {
                $objResult = InModuleScope DeviceInspectorCommon { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation Load -Name 'Viewer' -Version '1.0' }
            } finally {
                $env:ProgramFiles = $script:strProgramFiles
            }
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*sftmime.exe*not on the device*'
        }
    }
}
