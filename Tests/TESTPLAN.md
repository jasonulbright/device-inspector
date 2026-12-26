# Device Inspector: test plan

The suite runs with `Invoke-Checks.ps1` (Pester 5, PSScriptAnalyzer) under Windows PowerShell 5.1 and under PowerShell 7. The counts change with every release, so this page holds none. The lab run of each release gives the counts. A count is tests as run; each data row counts as one test.

Run: `.\Invoke-Checks.ps1` (lint, then tests). It runs in CI on both hosts (`.github/workflows/ci.yml`).

Window tests: `Window.Tests.ps1` and the other `*.Window.Tests.ps1` files open windows only when `SUITE_ALLOW_WINDOW_TESTS` is `1`. The CI workflow sets it. Otherwise Pester reports those tests as Skipped with that reason, not as Failed. `WindowGuard.Tests.ps1` tests the guard and checks that every test file that can open a window applies it. It opens no window. `ButtonStates.Window.Tests.ps1` needs the real mouse and runs only in a visible run (`SUITE_VISIBLE_WINDOWS=1`).

## What is covered

| Area | File | Contents |
|---|---|---|
| Module | `DeviceInspectorCommon.Tests.ps1` | The module functions with stubbed ConfigMgr commands |
| Panels | `DeviceInspectorPanels.Tests.ps1` | The read-only panels in `Module\DeviceInspectorPanels.ps1`: the client log list, the log parser, the filter, the client cache read and the read-only guard |
| Actions | `DeviceInspectorActions.Tests.ps1` | The device actions in `Module\DeviceInspectorActions.ps1` |
| Module and window | `DeviceInspectorWindow.Tests.ps1` | The module calls that the window makes |
| Windows | `Window.Tests.ps1` | Main window and Options dialog, both themes, 1024x720 and the work area: names, titles, no clipped text, nothing off screen, contrast |
| Chrome | `Chrome.Window.Tests.ps1` | Chrome and buttons of the main window, every dialog and popup, both themes |
| Density | `Density.Tests.ps1`, `Density.Window.Tests.ps1` | The compact 1080p layout from the XAML, and measured on screen with space-use checks |
| Button states | `ButtonStates.Window.Tests.ps1` | Hover, focus and pressed fills of the main window buttons, both themes (visible run only) |
| Window guard | `WindowGuard.Tests.ps1` | The opt-in guard and its use in every window test file |
| Theme guards | `Theme.Guard.Tests.ps1`, `Theme.Source.Guard.Tests.ps1`, `ButtonStyle.Guard.Tests.ps1`, `FontWeight.Guard.Tests.ps1`, `Footer.Guard.Tests.ps1` | White text on blue, fonts independent of the theme, banned words, one themed button style (also in the vendored SuiteCommon dialogs), Title Case, the footer |
| Encoding | `Encoding.Guard.Tests.ps1` | Plain ASCII in every PowerShell file and every file that PowerShell reads |
| Documents and images | `Documentation.Tests.ps1`, `Readme.Images.Guard.Tests.ps1`, `GuideImages.Guard.Tests.ps1` | Index and links, every README image is current, every guide image was produced by a capture run |
| Key handlers | `KeyHandlers.Tests.ps1` | Ctrl+F, Ctrl+B and Alt+Left on the window, and Enter in the Device box. Each handler is cut from its syntax tree and runs with plain objects in place of the controls; no window opens |
| Test documents | `TestDocuments.Guard.Tests.ps1` | This page and the Tests section of the README make no claim that the code contradicts |
| Start script | `Shell.Logic.Tests.ps1`, `Script.Contract.Tests.ps1`, `Startup.Tests.ps1` | The pure functions of `start-deviceinspector.ps1` cut from its syntax tree (action gate, view switch, status line, filters, preferences, Title Case), every named parameter of a call into the module or SuiteCommon, and the start without the Configuration Manager console |
| View data | `DeviceInspectorWindow.Tests.ps1` (Show-Inspection) | The rows that reach the controls, counted on real WPF controls that are not shown: an inspection in `Show-Inspection` (facts, applications, updates, collections and deployments grids, summary line, problems text) and the application filter |
| Capture tool | `GuideCapture.Tests.ps1` | The capture scripts parse, carry no secret and take the lab lock |
| Capture tool guards | `GuideCapture.Neutral.Guard.Tests.ps1`, `ProcessRules.Guard.Tests.ps1` | The lab folder carries the repository name, a shot moves the mouse away first, and a tool script stops only a process that it started |
| Text guards | `Lexicon.Guard.Tests.ps1`, `Tooltip.Guard.Tests.ps1`, `TitleCase.Data.Tests.ps1` | ConfigMgr wording and banned names, the tooltips, and the Title Case of the labels that the module hands to the window |
| Other guards | `Loading.Guard.Tests.ps1`, `RemovedFeature.Guard.Tests.ps1` | A load can be cancelled, and a removed third-party software catalog stays out of every file path and file text (the changelog keeps its history) |
| Alternate credentials | `Credential.Tests.ps1`, `Credential.Window.Tests.ps1` | The one credential in memory, one attempt after a refusal, no password outside memory, and the button in the window |
| Acting account | `ActingAccount.Tests.ps1` | The account that the action log and the confirmations name, for each kind of action |
| Site data | `Site.Isolation.Tests.ps1` | The data of each site stays in its own folder |
| Shell part | `Shell.Part.Tests.ps1` | The functions of `DeviceInspector.Shell.ps1` cut from its syntax tree |
| Page functions | `P*.Tests.ps1` | The module functions of each page or area, from WinRM and remote control to Defender, App-V 4.6, program update and the Intel AMT launchers, with mocks, stand-ins or fixtures |
| Page rows and actions | `Pages.Tests.ps1`, `PageActions.Tests.ps1`, `PatchVerdict.Tests.ps1` | The rows and texts of the pages, the change flow of the page actions and the update verdict |
| Page windows | `Pages.Window.Tests.ps1`, `ToolPages.Window.Tests.ps1`, `AdminPages.Window.Tests.ps1` | The pages in the real main window with stand-in reads; an action call is recorded and does not run |
| Window layout | `ColumnWidths.Window.Tests.ps1`, `HeaderCasing.Window.Tests.ps1`, `InspectBar.Window.Tests.ps1`, `DialogThemeToggle.Window.Tests.ps1` | Grid column widths, header case, the Inspect bar and a theme change with a dialog open |
| Test harness | `Stall.Window.Tests.ps1` | A window measurement that stops moving fails and does not hang the run |
| Regressions of audits and reviews | `AuditFindings.Tests.ps1`, `Hardening.Tests.ps1`, `ReviewFixes.Module.Tests.ps1`, `ReviewFixes.Scripts.Tests.ps1` | The shipped scripts, the action log, the client setup file check and other fixed findings |

## Not covered, and why

- The tests stub the ConfigMgr commands. No test calls a real site.
- The inspection, the actions and the reads run inside the window with a site and a device. The window tests use stand-in reads and record an action call; no test clicks through a real action.
- The App-V 4.6 tests run on a fixture and the Intel AMT tests on stub programs. No test uses a real App-V 4.6 client or vPro hardware.
- The settings save in SuiteCommon writes a temporary file and then replaces the settings file, so a failed write leaves the old file whole. The test of that function is in `app-packager-suite`.