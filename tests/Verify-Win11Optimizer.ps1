# ==============================================================================
# Win11_Optimizer_Pro v7.1.0.0 — 4-Tier Zero-Mutation E2E & Unit Verification
# ==============================================================================
[CmdletBinding()]
param(
    [ValidateSet('1', '2', '3', '4', 'All')]
    [string]$Tier = 'All',
    [string]$WorkspaceRoot = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $WorkspaceRoot = Split-Path $PSScriptRoot -Parent
    } else {
        $WorkspaceRoot = [System.IO.Directory]::GetCurrentDirectory()
    }
}
$WorkspaceRoot = [System.IO.Path]::GetFullPath($WorkspaceRoot)

# Enforce STA Threading for WPF XAML & Dispatcher tests
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
    $childArgs = @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-STA',
        '-File', $PSCommandPath,
        '-Tier', $Tier,
        '-WorkspaceRoot', $WorkspaceRoot
    )
    & powershell.exe @childArgs
    exit $LASTEXITCODE
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

# ==============================================================================
# 1. Test Tracking & Assertion Primitives
# ==============================================================================
$script:TestResults = New-Object System.Collections.ArrayList
$script:TestTempDir = $null
$script:PreSnapshot = $null

function Add-TestResult {
    param(
        [string]$Id,
        [int]$TierNum,
        [string]$Area,
        [string]$Name,
        [bool]$Passed,
        [string]$Reason = ''
    )
    $rec = [PSCustomObject]@{
        Id     = $Id
        Tier   = $TierNum
        Area   = $Area
        Name   = $Name
        Passed = $Passed
        Reason = $Reason
    }
    [void]$script:TestResults.Add($rec)
    if ($Passed) {
        Write-Host ("[PASS] {0} [{1}] {2}" -f $Id, $Area, $Name) -ForegroundColor Green
    } else {
        Write-Host ("[FAIL] {0} [{1}] {2} -- {3}" -f $Id, $Area, $Name, $Reason) -ForegroundColor Red
    }
}

function Invoke-TestCase {
    param(
        [string]$Id,
        [int]$TierNum,
        [string]$Area,
        [string]$Name,
        [scriptblock]$Body
    )
    try {
        & $Body
        Add-TestResult -Id $Id -TierNum $TierNum -Area $Area -Name $Name -Passed $true
    } catch {
        $msg = $_.Exception.Message
        if ([string]::IsNullOrWhiteSpace($msg)) { $msg = ($_ | Out-String).Trim() }
        Add-TestResult -Id $Id -TierNum $TierNum -Area $Area -Name $Name -Passed $false -Reason $msg
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message = 'Assertion failed: expected True')
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param($Actual, $Expected, [string]$Message = '')
    if ($Actual -ne $Expected) {
        if ([string]::IsNullOrWhiteSpace($Message)) {
            throw ("Expected '{0}' but got '{1}'" -f $Expected, $Actual)
        } else {
            throw ("{0} (Expected '{1}', Actual '{2}')" -f $Message, $Expected, $Actual)
        }
    }
}

function Assert-NotNull {
    param($Value, [string]$Message = 'Expected non-null value')
    if ($null -eq $Value) { throw $Message }
}

function Assert-Contains {
    param([string]$Text, [string]$Substring, [string]$Message = '')
    if ([string]::IsNullOrEmpty($Text) -or ($Text.IndexOf($Substring, [System.StringComparison]::Ordinal) -lt 0)) {
        if ([string]::IsNullOrWhiteSpace($Message)) {
            throw ("Expected text to contain '{0}'" -f $Substring)
        } else {
            throw $Message
        }
    }
}

# ==============================================================================
# 2. Host OS Snapshot & Zero-Mutation Guard
# ==============================================================================
function Get-FileSha256Safe([string]$Path) {
    if (-not (Test-Path $Path -PathType Leaf)) { return '<MISSING>' }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $hash = $sha.ComputeHash($bytes)
        return ([System.BitConverter]::ToString($hash)).Replace('-', '')
    } finally {
        $sha.Dispose()
    }
}

function Get-RegistrySubtreeSnapshot([string]$RegPath) {
    if (-not (Microsoft.PowerShell.Management\Test-Path $RegPath)) { return '<ABSENT>' }
    $lines = New-Object System.Collections.ArrayList
    $root = Microsoft.PowerShell.Management\Get-Item -Path $RegPath -ErrorAction SilentlyContinue
    if ($null -ne $root) {
        foreach ($vn in ($root.GetValueNames() | Sort-Object)) {
            $val = $root.GetValue($vn)
            [void]$lines.Add(("{0}::{1}={2}" -f $RegPath, $vn, [string]$val))
        }
    }
    $subs = @()
    try {
        $subs = @(Microsoft.PowerShell.Management\Get-ChildItem -Path $RegPath -Recurse -ErrorAction SilentlyContinue | Sort-Object PSPath)
    } catch {}
    foreach ($s in $subs) {
        $sp = $s.PSPath
        [void]$lines.Add("KEY::$sp")
        foreach ($vn in ($s.GetValueNames() | Sort-Object)) {
            $val = $s.GetValue($vn)
            [void]$lines.Add(("{0}::{1}={2}" -f $sp, $vn, [string]$val))
        }
    }
    return ($lines -join "`n")
}

function Get-HostOsSnapshot {
    $regSnap = Get-RegistrySubtreeSnapshot 'HKCU:\Software\Win11_Optimizer_Pro'

    $fwSnap = 'N/A'
    if (Get-Command 'Get-NetFirewallRule' -ErrorAction SilentlyContinue) {
        try {
            $rules = @(Microsoft.PowerShell.Core\Get-Command 'Get-NetFirewallRule' -ErrorAction Stop | Out-Null
                Get-NetFirewallRule -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -like 'Win11Opt_*' -or $_.Group -eq 'Win11_Optimizer_Pro' } |
                    Sort-Object Name |
                    ForEach-Object { "{0}|{1}|{2}|{3}" -f $_.Name, $_.Enabled, $_.Direction, $_.Action })
            $fwSnap = $rules -join ';'
        } catch {
            $fwSnap = 'ERR:' + $_.Exception.Message
        }
    }

    $schedSnap = 'N/A'
    if (Get-Command 'Get-ScheduledTask' -ErrorAction SilentlyContinue) {
        try {
            $t = Get-ScheduledTask -TaskName 'Win11_Optimizer_WeeklyMaint' -ErrorAction SilentlyContinue
            if ($null -eq $t) { $schedSnap = '<ABSENT>' }
            else { $schedSnap = "{0}|{1}" -f $t.TaskName, $t.State }
        } catch {
            $schedSnap = '<ABSENT>'
        }
    }

    $persSnap = Get-RegistrySubtreeSnapshot 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'

    $fileHashes = @{}
    foreach ($rel in @('optimizer_config.json', 'apps.json', 'build.ps1', 'Win11_Optimizer_GUI.ps1')) {
        $p = Join-Path $WorkspaceRoot $rel
        $fileHashes[$rel] = Get-FileSha256Safe $p
    }
    $srcDir = Join-Path $WorkspaceRoot 'src'
    if (Test-Path $srcDir) {
        foreach ($f in (Get-ChildItem -Path $srcDir -File | Sort-Object Name)) {
            $fileHashes[('src/' + $f.Name)] = Get-FileSha256Safe $f.FullName
        }
    }
    $logCount = @(Get-ChildItem -Path $WorkspaceRoot -Filter 'Win11_Optimizer_*.log' -ErrorAction SilentlyContinue).Count

    return [PSCustomObject]@{
        Registry   = $regSnap
        Firewall   = $fwSnap
        Scheduled  = $schedSnap
        ThemesReg  = $persSnap
        FileHashes = $fileHashes
        LogCount   = $logCount
    }
}

function Assert-ZeroHostMutation {
    param($Pre, $Post)
    Assert-NotNull $Pre 'PreSnapshot is null'
    Assert-NotNull $Post 'PostSnapshot is null'
    Assert-Equal $Post.Registry $Pre.Registry 'Host OS registry HKCU:\Software\Win11_Optimizer_Pro mutated'
    Assert-Equal $Post.Firewall $Pre.Firewall 'Host OS Win11Opt_* firewall rules mutated'
    Assert-Equal $Post.Scheduled $Pre.Scheduled 'Host OS Win11_Optimizer_WeeklyMaint scheduled task mutated'
    Assert-Equal $Post.ThemesReg $Pre.ThemesReg 'Host OS Personalize theme registry mutated'
    Assert-Equal $Post.LogCount $Pre.LogCount 'Workspace root log file count changed'
    foreach ($k in $Pre.FileHashes.Keys) {
        Assert-Equal $Post.FileHashes[$k] $Pre.FileHashes[$k] ("Workspace file mutated: {0}" -f $k)
    }
}

# ==============================================================================
# 3. Static Inspection & Harness Isolation Helpers
# ==============================================================================
$script:ExpectedBrushKeys = @(
    'BrushWindowBg', 'BrushHeaderBg', 'BrushHeaderSubText', 'BrushCardBg', 'BrushCardBorder',
    'BrushCardAltBg', 'BrushControlBg', 'BrushControlHoverBg', 'BrushControlBorder',
    'BrushTextPrimary', 'BrushTextSecondary', 'BrushTextMuted', 'BrushAccentPrimary',
    'BrushAccentHover', 'BrushAccentForeground', 'BrushSuccessText', 'BrushWarningText',
    'BrushDangerText', 'BrushTabActiveBg', 'BrushTabInactiveBg', 'BrushListHeaderBg',
    'BrushListRowHoverBg', 'BrushListRowSelectedBg', 'BrushLogBg', 'BrushLogFg'
)

function Test-Utf8Bom([string]$FilePath) {
    $b = [System.IO.File]::ReadAllBytes($FilePath)
    return ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
}

function Test-Ps51Ast([string]$FilePath) {
    $tok = $null
    $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($FilePath, [ref]$tok, [ref]$err)
    return [PSCustomObject]@{
        Ast    = $ast
        Tokens = $tok
        Errors = @($err)
    }
}

function Test-SetItemPropertyGuarded {
    param(
        [System.Management.Automation.Language.CommandAst]$SetCmd,
        [string]$PathArg
    )
    $cur = $SetCmd.Parent
    while ($null -ne $cur) {
        if ($cur -is [System.Management.Automation.Language.StatementBlockAst]) {
            foreach ($st in $cur.Statements) {
                if ($st.Extent.EndOffset -ge $SetCmd.Extent.StartOffset) { break }
                $tpMatches = @($st.FindAll({
                    param($tp)
                    $tp -is [System.Management.Automation.Language.CommandAst] -and
                    $tp.GetCommandName() -eq 'Test-Path' -and
                    $tp.Extent.Text -match [regex]::Escape($PathArg)
                }, $true))
                if ($tpMatches.Count -gt 0) { return $true }
            }
        } elseif ($cur -is [System.Management.Automation.Language.IfStatementAst]) {
            foreach ($cl in $cur.Clauses) {
                $bodyExt = $cl.Item2.Extent
                $inClauseBody = ($bodyExt.StartOffset -le $SetCmd.Extent.StartOffset -and $SetCmd.Extent.EndOffset -le $bodyExt.EndOffset)
                if (-not $inClauseBody) { continue }

                $tpCondMatches = @($cl.Item1.FindAll({
                    param($tp)
                    $tp -is [System.Management.Automation.Language.CommandAst] -and
                    $tp.GetCommandName() -eq 'Test-Path' -and
                    $tp.Extent.Text -match [regex]::Escape($PathArg)
                }, $true))
                foreach ($tp in $tpCondMatches) {
                    $negCount = 0
                    $anc = $tp.Parent
                    while ($null -ne $anc -and $anc.Extent.StartOffset -ge $cl.Item1.Extent.StartOffset) {
                        if ($anc -is [System.Management.Automation.Language.UnaryExpressionAst] -and
                            $anc.TokenKind -in @([System.Management.Automation.Language.TokenKind]::Not, [System.Management.Automation.Language.TokenKind]::Exclaim)) {
                            $negCount++
                        }
                        if ($anc -eq $cl.Item1) { break }
                        $anc = $anc.Parent
                    }
                    if (($negCount % 2) -eq 0) {
                        return $true
                    }
                    $niMatches = @($cl.Item2.FindAll({
                        param($ni)
                        $ni -is [System.Management.Automation.Language.CommandAst] -and
                        $ni.GetCommandName() -eq 'New-Item' -and
                        $ni.Extent.Text -match [regex]::Escape($PathArg) -and
                        $ni.Extent.EndOffset -lt $SetCmd.Extent.StartOffset
                    }, $true))
                    if ($niMatches.Count -gt 0) {
                        return $true
                    }
                }
            }
        }
        if ($cur -is [System.Management.Automation.Language.FunctionDefinitionAst]) { break }
        if ($cur -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and
            $cur.Parent -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
            $cur.Parent.Member.Extent.Text -like 'Add_*') { break }
        $cur = $cur.Parent
    }
    return $false
}

function Find-ForbiddenPs7Syntax([string]$FilePath, [string]$ContentOverride = $null) {
    $violations = New-Object System.Collections.ArrayList
    $tok = $null
    $err = $null
    if ($null -ne $ContentOverride) {
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($ContentOverride, [ref]$tok, [ref]$err)
    } else {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($FilePath, [ref]$tok, [ref]$err)
    }

    if ($null -ne $err -and $err.Count -gt 0) {
        foreach ($e in $err) {
            [void]$violations.Add(("L{0}: PS5.1 parse error ({1})" -f $e.Extent.StartLineNumber, $e.Message))
        }
    }

    if ($null -ne $ast) {
        $cmds = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)
        foreach ($c in $cmds) {
            $cname = $c.GetCommandName()
            if ($cname -eq 'ConvertFrom-Json') {
                foreach ($el in $c.CommandElements) {
                    if ($el -is [System.Management.Automation.Language.CommandParameterAst] -and $el.ParameterName -eq 'AsHashtable') {
                        [void]$violations.Add(("L{0}: Forbidden -AsHashtable on ConvertFrom-Json" -f $el.Extent.StartLineNumber))
                    }
                }
            }
        }
    }

    if ($null -ne $tok) {
        $forbiddenOps = @(
            ('?' + '?'),
            ('?' + '?='),
            ('&' + '&'),
            ('|' + '|')
        )
        foreach ($t in $tok) {
            if ($t.Kind -eq [System.Management.Automation.Language.TokenKind]::Comment -or
                $t.Kind -eq [System.Management.Automation.Language.TokenKind]::StringLiteral -or
                $t.Kind -eq [System.Management.Automation.Language.TokenKind]::StringExpandable -or
                $t.Kind -eq [System.Management.Automation.Language.TokenKind]::HereStringLiteral -or
                $t.Kind -eq [System.Management.Automation.Language.TokenKind]::HereStringExpandable) {
                continue
            }
            if ($forbiddenOps -contains $t.Text) {
                [void]$violations.Add(("L{0}: Forbidden PS7+ operator '{1}'" -f $t.Extent.StartLineNumber, $t.Text))
            }
        }
    }
    return @($violations)
}

function Get-AllTargetPs1Files {
    $list = New-Object System.Collections.ArrayList
    $srcDir = Join-Path $WorkspaceRoot 'src'
    if (Test-Path $srcDir) {
        foreach ($f in (Get-ChildItem -Path $srcDir -Filter '*.ps1' | Sort-Object Name)) {
            [void]$list.Add($f.FullName)
        }
    }
    $buildFile = Join-Path $WorkspaceRoot 'build.ps1'
    if (Test-Path $buildFile) { [void]$list.Add($buildFile) }

    $testsDir = Join-Path $WorkspaceRoot 'tests'
    if (Test-Path $testsDir) {
        foreach ($tf in (Get-ChildItem -Path $testsDir -Filter '*.ps1' | Sort-Object Name)) {
            [void]$list.Add($tf.FullName)
        }
    }
    if (-not ($list -contains $PSCommandPath)) {
        [void]$list.Add($PSCommandPath)
    }

    $bundleFile = Join-Path $WorkspaceRoot 'Win11_Optimizer_GUI.ps1'
    if (Test-Path $bundleFile) { [void]$list.Add($bundleFile) }
    return @($list)
}

function Get-InlineXamlEntries {
    $entries = New-Object System.Collections.ArrayList
    $mainXamlPath = Join-Path $WorkspaceRoot 'src\01_MainWindow.xaml'
    if (Test-Path $mainXamlPath) {
        [void]$entries.Add([PSCustomObject]@{
            VarName = 'xaml'
            Source  = 'src/01_MainWindow.xaml'
            XmlText = [System.IO.File]::ReadAllText($mainXamlPath, [System.Text.Encoding]::UTF8)
        })
    }
    $srcDir = Join-Path $WorkspaceRoot 'src'
    foreach ($f in (Get-ChildItem -Path $srcDir -Filter '*.ps1' | Sort-Object Name)) {
        $txt = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
        $ms = [regex]::Matches($txt, '\[xml\]\$(\w+Xaml)\s*=\s*@"\r?\n([\s\S]*?)\r?\n"@')
        foreach ($m in $ms) {
            [void]$entries.Add([PSCustomObject]@{
                VarName = $m.Groups[1].Value
                Source  = ('src/' + $f.Name)
                XmlText = $m.Groups[2].Value
            })
        }
    }
    return @($entries)
}

function Get-ExtractWin32Code {
    $initPath = Join-Path $WorkspaceRoot 'src\00_Init_And_Win32.ps1'
    $txt = [System.IO.File]::ReadAllText($initPath, [System.Text.Encoding]::UTF8)
    $m = [regex]::Match($txt, '\$win32Code\s*=\s*@"\r?\n([\s\S]*?)\r?\n"@')
    if (-not $m.Success) { throw 'Cannot find $win32Code block in src/00_Init_And_Win32.ps1' }
    return $m.Groups[1].Value
}

function Get-NeutralizedScriptBlock([scriptblock]$Original) {
    $src = $Original.ToString()
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($src, [ref]$tok, [ref]$err)
    $invokes = @($ast.FindAll({
        param($n)
        $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
        $n.Member.Value -eq 'Show' -and
        $n.Expression.Extent.Text -match 'MessageBox'
    }, $true) | Sort-Object { $_.Extent.StartOffset } -Descending)

    $patched = $src
    foreach ($inv in $invokes) {
        $s = $inv.Extent.StartOffset
        $e = $inv.Extent.EndOffset
        $patched = $patched.Substring(0, $s) + "'OK'" + $patched.Substring($e)
    }
    return [scriptblock]::Create($patched)
}

function Wait-BackgroundTaskComplete {
    param([int]$TimeoutMs = 15000)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [System.Windows.Threading.DispatcherOperationCallback]{
                param($f)
                $f.Continue = $false
                return $null
            },
            $frame
        ) | Out-Null
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)

        if ((-not $SyncHash.IsRunning) -and $SyncHash.BtnApply.IsEnabled) {
            break
        }
        Start-Sleep -Milliseconds 25
    }
    # Drain one extra cycle for the 300ms DispatcherTimer disposal
    $drainDeadline = $sw.ElapsedMilliseconds + 400
    while ($sw.ElapsedMilliseconds -lt $drainDeadline) {
        $frame2 = New-Object System.Windows.Threading.DispatcherFrame
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [System.Windows.Threading.DispatcherOperationCallback]{
                param($f)
                $f.Continue = $false
                return $null
            },
            $frame2
        ) | Out-Null
        [System.Windows.Threading.Dispatcher]::PushFrame($frame2)
        Start-Sleep -Milliseconds 30
    }
    if ($SyncHash.IsRunning) {
        throw ("Timed out waiting for background task completion after {0}ms" -f $TimeoutMs)
    }
}

function Get-ColorLuminance([System.Windows.Media.Color]$Color) {
    return ([int]$Color.R + [int]$Color.G + [int]$Color.B)
}

function Get-BrushHex([object]$BrushObj) {
    if ($null -eq $BrushObj) { return '' }
    if ($BrushObj -is [System.Windows.Media.SolidColorBrush]) {
        return ('#{0:X2}{1:X2}{2:X2}' -f $BrushObj.Color.R, $BrushObj.Color.G, $BrushObj.Color.B)
    }
    return [string]$BrushObj
}

function Invoke-ButtonClick([System.Windows.Controls.Button]$Button) {
    Assert-NotNull $Button 'Button is null'
    $args = New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)
    $Button.RaiseEvent($args)
}

function Invoke-InShimmedScope {
    param(
        [hashtable]$ServiceStore,
        [hashtable]$FirewallStore,
        [hashtable]$RegStore,
        [scriptblock]$Action
    )
    if ($null -eq $ServiceStore) { $ServiceStore = @{} }
    if ($null -eq $FirewallStore) { $FirewallStore = @{} }
    if ($null -eq $RegStore) { $RegStore = @{} }

    & {
        $script:MockServices = $ServiceStore
        $script:MockFirewall = $FirewallStore
        $script:MockReg = $RegStore
        $script:MockServiceCalls = New-Object System.Collections.ArrayList
        $script:MockFirewallCalls = New-Object System.Collections.ArrayList
        $script:MockCancelAfterFwRemoveCount = -1
        $script:MockFwRemoveCounter = 0

        function Bg-Log($msg) { Write-UiLog $msg }
        function Bg-Progress($percent, $stepText) { Set-UiProgress $percent $stepText }
        function Bg-RestoreButtons { Set-ActionButtonsEnabled $true }
        function Bg-GetThemeBrush([string]$ResourceKey, [string]$FallbackHex = '#0F172A') { return (Get-ThemeBrush $ResourceKey $FallbackHex) }
        function Bg-ApplyWindowTheme([System.Windows.Window]$TargetWindow, [string]$ThemeName = '') { Apply-WindowTheme $TargetWindow $ThemeName }

        function Start-BackgroundTask {
            param([scriptblock]$ScriptBlock, [hashtable]$Parameters = @{})
            if ($SyncHash.IsRunning) { return }
            $SyncHash.CancelRequested = $false
            Set-ActionButtonsEnabled $false
            $Params = $Parameters
            $safeSb = Get-NeutralizedScriptBlock $ScriptBlock
            try {
                & $safeSb
            } finally {
                Bg-RestoreButtons
            }
        }

        function Get-Service {
            param([string]$Name, $ErrorAction)
            if ([string]::IsNullOrWhiteSpace($Name)) {
                return @($script:MockServices.Values)
            }
            if ($script:MockServices.ContainsKey($Name)) {
                return $script:MockServices[$Name]
            }
            return $null
        }

        function Set-Service {
            param([string]$Name, [string]$StartupType, $ErrorAction)
            [void]$script:MockServiceCalls.Add([PSCustomObject]@{ Name = $Name; StartupType = $StartupType })
            if ($script:MockServices.ContainsKey($Name)) {
                $script:MockServices[$Name].StartType = $StartupType
            }
        }

        function Get-NetFirewallRule {
            param([string]$Name, [string]$DisplayGroup, [string]$Group, $ErrorAction)
            $all = @($script:MockFirewall.Values)
            if (-not [string]::IsNullOrWhiteSpace($Name)) {
                $all = @($all | Where-Object { $_.Name -like $Name })
            }
            $grp = if (-not [string]::IsNullOrWhiteSpace($Group)) { $Group } else { $DisplayGroup }
            if (-not [string]::IsNullOrWhiteSpace($grp)) {
                $all = @($all | Where-Object { $_.Group -eq $grp })
            }
            return $all
        }

        function New-NetFirewallRule {
            param([string]$Name, [string]$DisplayName, [string]$Group, [string]$Direction, [string]$Protocol, [string]$LocalPort, [string]$Action, [string]$Enabled = 'True', [string]$Program, $ErrorAction)
            $rule = [PSCustomObject]@{
                Name        = $Name
                DisplayName = if ($DisplayName) { $DisplayName } else { $Name }
                Group       = $Group
                Direction   = $Direction
                Protocol    = $Protocol
                LocalPort   = $LocalPort
                Action      = $Action
                Enabled     = $Enabled
                Program     = $Program
            }
            $script:MockFirewall[$Name] = $rule
            [void]$script:MockFirewallCalls.Add([PSCustomObject]@{ Op = 'Add'; Rule = $rule })
            return $rule
        }

        function Enable-NetFirewallRule {
            param([string]$Name, $ErrorAction)
            foreach ($k in @($script:MockFirewall.Keys)) {
                if ($k -like $Name) { $script:MockFirewall[$k].Enabled = 'True' }
            }
            [void]$script:MockFirewallCalls.Add([PSCustomObject]@{ Op = 'Enable'; Name = $Name })
        }

        function Disable-NetFirewallRule {
            param([string]$Name, $ErrorAction)
            foreach ($k in @($script:MockFirewall.Keys)) {
                if ($k -like $Name) { $script:MockFirewall[$k].Enabled = 'False' }
            }
            [void]$script:MockFirewallCalls.Add([PSCustomObject]@{ Op = 'Disable'; Name = $Name })
        }

        function Remove-NetFirewallRule {
            [CmdletBinding()]
            param(
                [string]$Name,
                [string]$Group,
                [string]$DisplayGroup,
                [Parameter(ValueFromPipeline=$true)]$InputObject
            )
            process {
                $targets = @()
                if ($null -ne $InputObject) {
                    foreach ($obj in @($InputObject)) {
                        if ($obj -is [string]) { $targets += $obj }
                        elseif ($null -ne $obj.Name) { $targets += $obj.Name }
                    }
                } elseif (-not [string]::IsNullOrWhiteSpace($Name)) {
                    $targets += @($script:MockFirewall.Keys | Where-Object { $_ -like $Name })
                } else {
                    $grp = if (-not [string]::IsNullOrWhiteSpace($Group)) { $Group } else { $DisplayGroup }
                    if (-not [string]::IsNullOrWhiteSpace($grp)) {
                        $targets += @($script:MockFirewall.Keys | Where-Object { $script:MockFirewall[$_].Group -eq $grp })
                    }
                }
                foreach ($t in $targets) {
                    if ($script:MockFirewall.ContainsKey($t)) {
                        $script:MockFirewall.Remove($t)
                        [void]$script:MockFirewallCalls.Add([PSCustomObject]@{ Op = 'Remove'; Name = $t })
                        $script:MockFwRemoveCounter++
                        if ($script:MockCancelAfterFwRemoveCount -gt 0 -and $script:MockFwRemoveCounter -ge $script:MockCancelAfterFwRemoveCount) {
                            $SyncHash.CancelRequested = $true
                        }
                    }
                }
            }
        }

        function Test-Path {
            param([string]$Path, [string]$PathType, $ErrorAction)
            if ($Path -like 'HKCU:\Software\Win11_Optimizer_Pro*') {
                return $script:MockReg.ContainsKey($Path)
            }
            return Microsoft.PowerShell.Management\Test-Path @PSBoundParameters
        }

        function New-Item {
            param([string]$Path, [string]$ItemType, [switch]$Force, $ErrorAction)
            if ($Path -like 'HKCU:\Software\Win11_Optimizer_Pro*') {
                if (-not $script:MockReg.ContainsKey($Path)) {
                    $script:MockReg[$Path] = @{}
                }
                return $script:MockReg[$Path]
            }
            return Microsoft.PowerShell.Management\New-Item @PSBoundParameters
        }

        function Get-Item {
            param([string]$Path, $ErrorAction)
            if ($Path -like 'HKCU:\Software\Win11_Optimizer_Pro*') {
                if (-not $script:MockReg.ContainsKey($Path)) { return $null }
                $dict = $script:MockReg[$Path]
                $obj = New-Object PSObject
                $obj | Add-Member -MemberType NoteProperty -Name 'Property' -Value @($dict.Keys)
                $obj | Add-Member -MemberType ScriptMethod -Name 'GetValueNames' -Value { return @($this.Property) }
                $obj | Add-Member -MemberType ScriptMethod -Name 'GetValue' -Value { param($n) return $dict[$n] }.GetNewClosure()
                return $obj
            }
            return Microsoft.PowerShell.Management\Get-Item @PSBoundParameters
        }

        function Get-ItemProperty {
            param([string]$Path, [string]$Name, $ErrorAction)
            if ($Path -like 'HKCU:\Software\Win11_Optimizer_Pro*') {
                if (-not $script:MockReg.ContainsKey($Path)) { return $null }
                $dict = $script:MockReg[$Path]
                if ($Name) {
                    if (-not $dict.ContainsKey($Name)) { return $null }
                    $o = New-Object PSObject
                    $o | Add-Member -MemberType NoteProperty -Name $Name -Value $dict[$Name]
                    return $o
                }
                $allObj = New-Object PSObject
                foreach ($k in $dict.Keys) {
                    $allObj | Add-Member -MemberType NoteProperty -Name $k -Value $dict[$k]
                }
                return $allObj
            }
            return Microsoft.PowerShell.Management\Get-ItemProperty @PSBoundParameters
        }

        function Set-ItemProperty {
            param([string]$Path, [string]$Name, $Value, [string]$Type, [switch]$Force, $ErrorAction)
            if ($Path -like 'HKCU:\Software\Win11_Optimizer_Pro*') {
                if (-not $script:MockReg.ContainsKey($Path)) {
                    throw [System.Management.Automation.ItemNotFoundException]::new("Cannot find path '$Path'")
                }
                $script:MockReg[$Path][$Name] = $Value
                return
            }
            Microsoft.PowerShell.Management\Set-ItemProperty @PSBoundParameters
        }

        function Remove-ItemProperty {
            param([string]$Path, [string]$Name, $ErrorAction)
            if ($Path -like 'HKCU:\Software\Win11_Optimizer_Pro*') {
                if ($script:MockReg.ContainsKey($Path) -and $script:MockReg[$Path].ContainsKey($Name)) {
                    $script:MockReg[$Path].Remove($Name)
                }
                return
            }
            Microsoft.PowerShell.Management\Remove-ItemProperty @PSBoundParameters
        }

        function Remove-Item {
            param([string]$Path, [switch]$Recurse, [switch]$Force, $ErrorAction)
            if ($Path -like 'HKCU:\Software\Win11_Optimizer_Pro*') {
                foreach ($k in @($script:MockReg.Keys | Where-Object { $_ -eq $Path -or $_ -like ($Path + '\*') })) {
                    $script:MockReg.Remove($k)
                }
                return
            }
            Microsoft.PowerShell.Management\Remove-Item @PSBoundParameters
        }

        function Stop-Process { param($Name, $Id, [switch]$Force, $ErrorAction) }
        function Start-Process { param($FilePath, $ArgumentList, $WindowStyle, [switch]$Wait, [switch]$PassThru) }

        & $Action
    }
}

# ==============================================================================
# 4. Initialize Isolated Headless STA Harness
# ==============================================================================
$script:HarnessReady = $false
$script:HarnessError = ''

function Initialize-TestHarness {
    $script:TestTempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("w11opt_test_" + [Guid]::NewGuid().ToString("N"))
    New-Item -Path $script:TestTempDir -ItemType Directory -Force | Out-Null

    foreach ($asset in @('optimizer_config.json', 'apps.json', 'optimizer.ico')) {
        $srcAsset = Join-Path $WorkspaceRoot $asset
        if (Test-Path $srcAsset) {
            Copy-Item -Path $srcAsset -Destination (Join-Path $script:TestTempDir $asset) -Force
        }
    }

    # Sanitize UAC elevation if-block in 00_Init_And_Win32.ps1 using AST extent matching
    $initPath = Join-Path $WorkspaceRoot 'src\00_Init_And_Win32.ps1'
    $initText = [System.IO.File]::ReadAllText($initPath, [System.Text.Encoding]::UTF8)
    $tok = $null; $err = $null
    $initAst = [System.Management.Automation.Language.Parser]::ParseInput($initText, [ref]$tok, [ref]$err)
    if ($err.Count -gt 0) {
        throw ("00_Init_And_Win32.ps1 has PS5.1 parse errors: {0}" -f $err[0].Message)
    }

    $uacIf = $initAst.Find({
        param($n)
        if ($n -is [System.Management.Automation.Language.IfStatementAst]) {
            $txt = $n.Extent.Text
            $hasExit = $null -ne $n.Find({ param($c) $c -is [System.Management.Automation.Language.ExitStatementAst] }, $true)
            return ($txt -match 'IsInRole' -and $hasExit)
        }
        return $false
    }, $true)

    if ($null -eq $uacIf) {
        throw 'Expected UAC elevation if-block not found in src/00_Init_And_Win32.ps1'
    }

    $sOff = $uacIf.Extent.StartOffset
    $eOff = $uacIf.Extent.EndOffset
    $sanitizedInit = $initText.Substring(0, $sOff) + "# [TEST HARNESS: UAC elevation skipped]" + $initText.Substring($eOff)

    # Verify no stray top-level exit remains
    $tok2 = $null; $err2 = $null
    $sanAst = [System.Management.Automation.Language.Parser]::ParseInput($sanitizedInit, [ref]$tok2, [ref]$err2)
    $strayExits = @($sanAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.ExitStatementAst] }, $true))
    if ($strayExits.Count -gt 0) {
        throw 'Sanitized 00_Init_And_Win32.ps1 still contains an exit statement'
    }

    $prevEap = $script:ErrorActionPreference
    $script:ErrorActionPreference = 'Continue'
    $ErrorActionPreference = 'Continue'
    function Get-CimInstance {
        param([string]$ClassName, [string]$Filter, $ErrorAction)
        try {
            if ($Filter) {
                return CimCmdlets\Get-CimInstance -ClassName $ClassName -Filter $Filter -ErrorAction SilentlyContinue
            }
            return CimCmdlets\Get-CimInstance -ClassName $ClassName -ErrorAction SilentlyContinue
        } catch {
            return $null
        }
    }
    try {
        . ([scriptblock]::Create($sanitizedInit))

        # Immediately redirect all mutable paths to isolated $script:TestTempDir BEFORE 02_Core_Engine.ps1 loads
        $script:ScriptDir      = $script:TestTempDir
        $script:LogFilePath    = Join-Path $script:TestTempDir ("Win11_Optimizer_Test_" + (Get-Date).ToString("yyyyMMdd_HHmmss") + ".log")
        $script:ConfigFilePath = Join-Path $script:TestTempDir "optimizer_config.json"
        $script:AppsJsonPath   = Join-Path $script:TestTempDir "apps.json"
        $script:BackupRootDir  = Join-Path $script:TestTempDir "backup"

        $xamlPath = Join-Path $WorkspaceRoot 'src\01_MainWindow.xaml'
        [xml]$script:xaml = [System.IO.File]::ReadAllText($xamlPath, [System.Text.Encoding]::UTF8)

        # Load modules 02 through 07 (excluding 99_Launch.ps1) in current script scope
        $mods = Get-ChildItem -Path (Join-Path $WorkspaceRoot 'src') -Filter '*.ps1' |
            Where-Object { $_.Name -ge '02_' -and $_.Name -lt '99_' } |
            Sort-Object Name

        foreach ($m in $mods) {
            $mText = [System.IO.File]::ReadAllText($m.FullName, [System.Text.Encoding]::UTF8)
            . ([scriptblock]::Create($mText))
        }
    } finally {
        Remove-Item Function:\Get-CimInstance -ErrorAction SilentlyContinue
        $script:ErrorActionPreference = $prevEap
        $ErrorActionPreference = $prevEap
    }

    $script:HarnessReady = $true
}

function Close-TestHarness {
    try {
        if ($null -ne $script:SyncHash -and $script:SyncHash.IsRunning) {
            $script:SyncHash.CancelRequested = $true
            try { Wait-BackgroundTaskComplete -TimeoutMs 3000 } catch {}
        }
    } catch {}
    try {
        if ($null -ne $script:LiveMetricsTimer) {
            $script:LiveMetricsTimer.Stop()
        }
    } catch {}
    try {
        if ($null -ne $script:window) {
            $script:window.Close()
            $frame = New-Object System.Windows.Threading.DispatcherFrame
            [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
                [System.Windows.Threading.DispatcherPriority]::Background,
                [System.Windows.Threading.DispatcherOperationCallback]{ param($f) $f.Continue = $false; return $null },
                $frame
            ) | Out-Null
            [System.Windows.Threading.Dispatcher]::PushFrame($frame)
        }
    } catch {}
    try {
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown()
    } catch {}
    try {
        if ($null -ne $script:TestTempDir -and (Test-Path $script:TestTempDir)) {
            Remove-Item -Path $script:TestTempDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Ensure-Harness {
    if (-not $script:HarnessReady) {
        throw ("Test harness failed to initialize: {0}" -f $script:HarnessError)
    }
}

# ==============================================================================
# 5. Execute Verification Suite
# ==============================================================================
$script:PreSnapshot = Get-HostOsSnapshot

try {
    try {
        . Initialize-TestHarness
    } catch {
        $script:HarnessReady = $false
        $script:HarnessError = $_.Exception.Message
        Write-Host ("[WARN] Harness load error: {0}" -f $script:HarnessError) -ForegroundColor Yellow
    }

    # ==========================================================================
    # TIER 1 — Isolated Feature Coverage (38 Tests: F1=7, F2=7, F3=6, F4=6, F5=6, F6=6)
    # ==========================================================================
    if ($Tier -eq '1' -or $Tier -eq 'All') {
        Write-Host "`n=== TIER 1: Isolated Feature Coverage ===" -ForegroundColor Cyan

        # --- F1 (7 tests) ---
        Invoke-TestCase -Id 'T1-F1-01' -TierNum 1 -Area 'F1' -Name 'UTF-8 with BOM on all scripts' -Body {
            $files = Get-AllTargetPs1Files
            Assert-True ($files.Count -ge 10) ("Expected >= 10 scripts, found {0}" -f $files.Count)
            $missing = @()
            foreach ($f in $files) {
                if (-not (Test-Utf8Bom $f)) { $missing += $f }
            }
            Assert-True ($missing.Count -eq 0) ("Missing UTF-8 BOM (EF BB BF): {0}" -f ($missing -join '; '))
        }

        Invoke-TestCase -Id 'T1-F1-02' -TierNum 1 -Area 'F1' -Name 'PS 5.1 AST zero syntax errors' -Body {
            $files = Get-AllTargetPs1Files
            $errs = @()
            foreach ($f in $files) {
                $res = Test-Ps51Ast $f
                foreach ($e in $res.Errors) {
                    $errs += ("{0}:L{1}: {2}" -f (Split-Path $f -Leaf), $e.Extent.StartLineNumber, $e.Message)
                }
            }
            Assert-True ($errs.Count -eq 0) ("PS 5.1 AST syntax errors: {0}" -f ($errs -join ' | '))
        }

        Invoke-TestCase -Id 'T1-F1-03' -TierNum 1 -Area 'F1' -Name 'Forbidden PS 7+ syntax scan' -Body {
            $files = Get-AllTargetPs1Files
            $allV = @()
            foreach ($f in $files) {
                $v = Find-ForbiddenPs7Syntax -FilePath $f
                foreach ($item in $v) { $allV += ("{0}: {1}" -f (Split-Path $f -Leaf), $item) }
            }
            Assert-True ($allV.Count -eq 0) ("Forbidden PS7+ syntax detected: {0}" -f ($allV -join ' | '))
        }

        Invoke-TestCase -Id 'T1-F1-04' -TierNum 1 -Area 'F1' -Name 'build.ps1 contract & -SkipExe execution in temp copy' -Body {
            $buildPath = Join-Path $WorkspaceRoot 'build.ps1'
            Assert-True (Test-Path $buildPath) 'build.ps1 not found'
            $bText = [System.IO.File]::ReadAllText($buildPath, [System.Text.Encoding]::UTF8)
            $astInfo = Test-Ps51Ast $buildPath
            Assert-Equal $astInfo.Errors.Count 0 'build.ps1 has AST errors'

            $verParam = $astInfo.Ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Version' } | Select-Object -First 1
            Assert-NotNull $verParam 'build.ps1 missing $Version parameter'
            Assert-True ($verParam.DefaultValue.Value -match '^\d+\.\d+\.\d+\.\d+$') ("build.ps1 default -Version is not a 4-part version: {0}" -f $verParam.DefaultValue.Value)

            Assert-True ($bText -match 'build\.ps1' -or $bText -match 'PSCommandPath') 'build.ps1 does not self-check BOM/AST'
            Assert-True ($bText -match [regex]::Escape('\w+Xaml')) 'build.ps1 XAML regex does not generalize to \[xml\]$\w+Xaml'

            $repoCopy = Join-Path $script:TestTempDir 'repo_build_t1'
            New-Item -Path $repoCopy -ItemType Directory -Force | Out-Null
            Copy-Item -Path (Join-Path $WorkspaceRoot 'src') -Destination (Join-Path $repoCopy 'src') -Recurse -Force
            foreach ($rf in @('build.ps1', 'apps.json', 'optimizer_config.json', 'optimizer.ico')) {
                $sp = Join-Path $WorkspaceRoot $rf
                if (Test-Path $sp) { Copy-Item -Path $sp -Destination (Join-Path $repoCopy $rf) -Force }
            }

            $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoCopy 'build.ps1') -SkipExe 2>&1
            Assert-Equal $LASTEXITCODE 0 ("build.ps1 -SkipExe failed (exit {0}): {1}" -f $LASTEXITCODE, ($out -join ' '))
            $genBundle = Join-Path $repoCopy 'Win11_Optimizer_GUI.ps1'
            Assert-True (Test-Path $genBundle) 'Bundled Win11_Optimizer_GUI.ps1 not produced'
            Assert-True (Test-Utf8Bom $genBundle) 'Generated Win11_Optimizer_GUI.ps1 lacks UTF-8 BOM'
        }

        Invoke-TestCase -Id 'T1-F1-05' -TierNum 1 -Area 'F1' -Name 'Inline C# compilation & API surface' -Body {
            $csCode = Get-ExtractWin32Code
            $provider = [Microsoft.CSharp.CSharpCodeProvider]::CreateProvider('CSharp')
            $cp = New-Object System.CodeDom.Compiler.CompilerParameters
            $cp.GenerateInMemory = $true
            [void]$cp.ReferencedAssemblies.Add('System.dll')
            $res = $provider.CompileAssemblyFromSource($cp, $csCode)
            Assert-True (-not $res.Errors.HasErrors) ("C# compile error: {0}" -f (($res.Errors | ForEach-Object { $_.ErrorText }) -join '; '))
            $asm = $res.CompiledAssembly
            $dispType = $asm.GetType('DisplayHelper')
            $sysType  = $asm.GetType('SystemToolsHelper')
            Assert-NotNull $dispType 'DisplayHelper type missing'
            Assert-NotNull $sysType 'SystemToolsHelper type missing'
            Assert-NotNull ($dispType.GetMethod('SetAllMonitorsMaxRefreshRate')) 'SetAllMonitorsMaxRefreshRate missing'
            Assert-NotNull ($sysType.GetMethod('GetCpuUsagePercent')) 'GetCpuUsagePercent missing'
            Assert-NotNull ($sysType.GetMethod('GetMemorySnapshotGB')) 'GetMemorySnapshotGB missing'
            Assert-NotNull ($sysType.GetMethod('TrimAllWorkingSets')) 'TrimAllWorkingSets missing'
        }

        Invoke-TestCase -Id 'T1-F1-06' -TierNum 1 -Area 'F1' -Name 'All 6 WPF XAML load & Get-Ctrl binding integrity' -Body {
            $entries = Get-InlineXamlEntries
            $varNames = @($entries | ForEach-Object { $_.VarName })
            foreach ($req in @('xaml', 'dlgXaml', 'svcXaml', 'procXaml', 'lfXaml', 'fwXaml')) {
                Assert-True ($varNames -contains $req) ("Missing XAML window declaration: {0}" -f $req)
            }
            Assert-True ($entries.Count -ge 6) ("Expected >= 6 XAML windows, found {0}" -f $entries.Count)

            $mainNames = @()
            foreach ($ent in $entries) {
                [xml]$doc = $ent.XmlText
                $obj = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
                Assert-True ($obj -is [System.Windows.Window]) ("{0} did not load as Window" -f $ent.VarName)
                if ($ent.VarName -eq 'xaml') {
                    $mainNames = [regex]::Matches($ent.XmlText, 'x:Name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
                }
            }

            $ctrlRefs = New-Object System.Collections.Generic.HashSet[string]
            foreach ($f in (Get-ChildItem -Path (Join-Path $WorkspaceRoot 'src') -Filter '*.ps1')) {
                $txt = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
                foreach ($m in [regex]::Matches($txt, 'Get-Ctrl\s+"([^"]+)"')) {
                    [void]$ctrlRefs.Add($m.Groups[1].Value)
                }
            }
            $missing = @($ctrlRefs | Where-Object { $mainNames -notcontains $_ })
            Assert-True ($missing.Count -eq 0) ("Get-Ctrl references missing in 01_MainWindow.xaml: {0}" -f ($missing -join ', '))
        }

        Invoke-TestCase -Id 'T1-F1-07' -TierNum 1 -Area 'F1' -Name 'JSON validity & dynamic version sync across core files' -Body {
            $appsRaw = Get-Content -Path (Join-Path $WorkspaceRoot 'apps.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            Assert-True (@($appsRaw).Count -ge 1) 'apps.json must contain >= 1 item'
            foreach ($a in $appsRaw) {
                Assert-True (-not [string]::IsNullOrWhiteSpace($a.Id)) 'apps.json item missing Id'
                Assert-True (-not [string]::IsNullOrWhiteSpace($a.Name)) 'apps.json item missing Name'
            }
            $cfgRaw = Get-Content -Path (Join-Path $WorkspaceRoot 'optimizer_config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            Assert-NotNull $cfgRaw 'optimizer_config.json parsed as null'
            Assert-True ($null -ne $cfgRaw.PSObject.Properties['AppTheme']) 'optimizer_config.json missing AppTheme key'

            $bTxt = [System.IO.File]::ReadAllText((Join-Path $WorkspaceRoot 'build.ps1'), [System.Text.Encoding]::UTF8)
            $mVer = [regex]::Match($bTxt, '\$Version\s*=\s*"(\d+\.\d+\.\d+\.\d+)"')
            Assert-True $mVer.Success 'Cannot extract default $Version from build.ps1'
            $curVer = $mVer.Groups[1].Value
            $verParts = $curVer.Split('.')
            $majMin = "$($verParts[0]).$($verParts[1])"
            $curEsc = [regex]::Escape($curVer)
            $mmEsc  = [regex]::Escape("v$majMin")

            $targets = @(
                @{ Rel = 'SPEC.md'; Require = "$curEsc|$mmEsc"; Forbid = '7\.0\.0\.0|v7\.0' },
                @{ Rel = 'GEMINI.md'; Require = $curEsc; Forbid = '7\.0\.0\.0' },
                @{ Rel = 'build.ps1'; Require = $curEsc; Forbid = '7\.0\.0\.0' },
                @{ Rel = 'src\00_Init_And_Win32.ps1'; Require = $mmEsc; Forbid = 'v7\.0' },
                @{ Rel = 'src\01_MainWindow.xaml'; Require = $curEsc; Forbid = 'v7\.0' },
                @{ Rel = 'src\02_Core_Engine.ps1'; Require = $curEsc; Forbid = 'v7\.0' }
            )
            $drift = @()
            foreach ($t in $targets) {
                $p = Join-Path $WorkspaceRoot $t.Rel
                $txt = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)
                if ($txt -notmatch $t.Require) { $drift += ("{0} missing {1}" -f $t.Rel, $t.Require) }
                if ($txt -match $t.Forbid) { $drift += ("{0} has stale {1}" -f $t.Rel, $t.Forbid) }
            }
            Assert-True ($drift.Count -eq 0) ("Version sync drift: {0}" -f ($drift -join '; '))
        }

        Invoke-TestCase -Id 'T1-F9-01' -TierNum 1 -Area 'F9' -Name '08_Desktop_Widgets.ps1 modularity, BOM, AST & resource-safety contract' -Body {
            $wPath = Join-Path $WorkspaceRoot 'src\08_Desktop_Widgets.ps1'
            Assert-True (Test-Path $wPath) 'src\08_Desktop_Widgets.ps1 not found'
            $bytes = [System.IO.File]::ReadAllBytes($wPath)
            Assert-True ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) '08_Desktop_Widgets.ps1 missing UTF-8 BOM'
            $astInfo = Test-Ps51Ast $wPath
            Assert-Equal $astInfo.Errors.Count 0 '08_Desktop_Widgets.ps1 has PS 5.1 AST errors'
            $wTxt = [System.IO.File]::ReadAllText($wPath, [System.Text.Encoding]::UTF8)
            foreach ($sym in @('Toggle-SystemHudOverlay', 'Toggle-AppDockOverlay', 'Show-DockWindowSwitcher', 'Load-DockSettings', 'Save-DockSettings', 'Get-FrozenBrush', 'Open-MainWindowOrRelaunch', 'GetProcessCount', 'DeleteObject', 'ReleaseComObject')) {
                Assert-True ($wTxt -match [regex]::Escape($sym)) ("08_Desktop_Widgets.ps1 missing expected symbol: {0}" -f $sym)
            }
        }

        Invoke-TestCase -Id 'T1-F9-02' -TierNum 1 -Area 'F9' -Name 'SystemToolsHelper Win32 extensions & Get-FrozenBrush cache' -Body {
            Ensure-Harness
            $pc = [SystemToolsHelper]::GetProcessCount()
            Assert-True ($pc -ge 0) ("GetProcessCount returned negative: {0}" -f $pc)
            $noneWins = @([SystemToolsHelper]::GetWindowsByProcessName('__nonexistent_proc_xyz_999__'))
            Assert-Equal $noneWins.Count 0 'Nonexistent process should return 0 windows'
            $b1 = Get-FrozenBrush '#38BDF8'
            $b2 = Get-FrozenBrush '#38bdf8'
            Assert-NotNull $b1 'Get-FrozenBrush returned null'
            Assert-True $b1.IsFrozen 'Get-FrozenBrush result is not frozen'
            Assert-True ([object]::ReferenceEquals($b1, $b2)) 'Get-FrozenBrush did not return cached instance'
        }

        # --- F2 (7 tests) ---
        Invoke-TestCase -Id 'T1-F2-01' -TierNum 1 -Area 'F2' -Name '01_MainWindow.xaml 25 DynamicResource brush keys' -Body {
            Ensure-Harness
            foreach ($k in $script:ExpectedBrushKeys) {
                Assert-True ($script:window.Resources.Contains($k)) ("Missing Window.Resources brush key: {0}" -f $k)
                $val = $script:window.Resources[$k]
                Assert-True ($val -is [System.Windows.Media.SolidColorBrush]) ("Resource {0} is not SolidColorBrush" -f $k)
            }
            $xamlTxt = [System.IO.File]::ReadAllText((Join-Path $WorkspaceRoot 'src\01_MainWindow.xaml'), [System.Text.Encoding]::UTF8)
            $dynRefs = [regex]::Matches($xamlTxt, '\{DynamicResource\s+([A-Za-z0-9_]+)\}') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique
            Assert-True ($dynRefs.Count -gt 0) '01_MainWindow.xaml has no DynamicResource references'
            $unresolved = @($dynRefs | Where-Object { -not $script:window.Resources.Contains($_) })
            Assert-True ($unresolved.Count -eq 0) ("Unresolved DynamicResource keys: {0}" -f ($unresolved -join ', '))
        }

        Invoke-TestCase -Id 'T1-F2-02' -TierNum 1 -Area 'F2' -Name 'BtnAppThemeToggle distinct from OS theme buttons' -Body {
            Ensure-Harness
            $toggle = $script:window.FindName('BtnAppThemeToggle')
            Assert-NotNull $toggle 'BtnAppThemeToggle missing in XAML'
            Assert-NotNull $SyncHash.BtnAppThemeToggle 'BtnAppThemeToggle missing in $SyncHash'
            Assert-NotNull $BtnThemeDark 'BtnThemeDark missing'
            Assert-NotNull $BtnThemeLight 'BtnThemeLight missing'
            Assert-True (-not [object]::ReferenceEquals($toggle, $BtnThemeDark)) 'BtnAppThemeToggle aliases BtnThemeDark'
            Assert-True (-not [object]::ReferenceEquals($toggle, $BtnThemeLight)) 'BtnAppThemeToggle aliases BtnThemeLight'
        }

        Invoke-TestCase -Id 'T1-F2-03' -TierNum 1 -Area 'F2' -Name 'Get-ThemePalette Light & Dark completeness' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Get-ThemePalette' -ErrorAction SilentlyContinue) 'Get-ThemePalette undefined'
            $light = Get-ThemePalette 'Light'
            $dark  = Get-ThemePalette 'Dark'
            Assert-True ($light -is [hashtable]) 'Light palette must be hashtable'
            Assert-True ($dark -is [hashtable]) 'Dark palette must be hashtable'
            foreach ($k in $script:ExpectedBrushKeys) {
                Assert-True ($light.ContainsKey($k)) ("Light palette missing {0}" -f $k)
                Assert-True ($dark.ContainsKey($k)) ("Dark palette missing {0}" -f $k)
                Assert-True ($light[$k] -match '^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$') ("Invalid Light hex for {0}: {1}" -f $k, $light[$k])
                Assert-True ($dark[$k] -match '^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$') ("Invalid Dark hex for {0}: {1}" -f $k, $dark[$k])
            }
            Assert-True ($light['BrushWindowBg'] -ne $dark['BrushWindowBg']) 'Light & Dark BrushWindowBg must differ'
            Assert-True ($light['BrushTextPrimary'] -ne $dark['BrushTextPrimary']) 'Light & Dark BrushTextPrimary must differ'
        }

        Invoke-TestCase -Id 'T1-F2-04' -TierNum 1 -Area 'F2' -Name 'Apply-AppTheme switches Light <-> Dark' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Apply-AppTheme' -ErrorAction SilentlyContinue) 'Apply-AppTheme undefined'
            $darkPal = Get-ThemePalette 'Dark'
            $lightPal = Get-ThemePalette 'Light'

            Apply-AppTheme 'Dark' | Out-Null
            Assert-Equal $script:CurrentAppTheme 'Dark' 'CurrentAppTheme did not switch to Dark'
            Assert-Equal (Get-BrushHex $script:window.Resources['BrushWindowBg']) $darkPal['BrushWindowBg'].ToUpper() 'Dark BrushWindowBg mismatch'
            Assert-Equal (Get-BrushHex $script:window.Resources['BrushTextPrimary']) $darkPal['BrushTextPrimary'].ToUpper() 'Dark BrushTextPrimary mismatch'
            $darkBtnText = [string]$SyncHash.BtnAppThemeToggle.Content

            Apply-AppTheme 'Light' | Out-Null
            Assert-Equal $script:CurrentAppTheme 'Light' 'CurrentAppTheme did not switch to Light'
            Assert-Equal (Get-BrushHex $script:window.Resources['BrushWindowBg']) $lightPal['BrushWindowBg'].ToUpper() 'Light BrushWindowBg mismatch'
            Assert-Equal (Get-BrushHex $script:window.Resources['BrushTextPrimary']) $lightPal['BrushTextPrimary'].ToUpper() 'Light BrushTextPrimary mismatch'
            $lightBtnText = [string]$SyncHash.BtnAppThemeToggle.Content
            Assert-True ($darkBtnText -ne $lightBtnText) 'BtnAppThemeToggle text did not change on theme toggle'
        }

        Invoke-TestCase -Id 'T1-F2-05' -TierNum 1 -Area 'F2' -Name 'Get-ThemeBrush resolves valid key' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Get-ThemeBrush' -ErrorAction SilentlyContinue) 'Get-ThemeBrush undefined'
            Apply-AppTheme 'Dark' | Out-Null
            $bDark = Get-ThemeBrush 'BrushAccentPrimary' '#000000'
            Assert-True ($bDark -is [System.Windows.Media.SolidColorBrush]) 'Get-ThemeBrush did not return SolidColorBrush'
            Assert-Equal (Get-BrushHex $bDark) (Get-ThemePalette 'Dark')['BrushAccentPrimary'].ToUpper() 'Dark BrushAccentPrimary mismatch'

            Apply-AppTheme 'Light' | Out-Null
            $bLight = Get-ThemeBrush 'BrushAccentPrimary' '#000000'
            Assert-Equal (Get-BrushHex $bLight) (Get-ThemePalette 'Light')['BrushAccentPrimary'].ToUpper() 'Light BrushAccentPrimary mismatch'
        }

        Invoke-TestCase -Id 'T1-F2-06' -TierNum 1 -Area 'F2' -Name 'Apply-WindowTheme propagates to sub-windows' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Apply-WindowTheme' -ErrorAction SilentlyContinue) 'Apply-WindowTheme undefined'
            $dlgEntry = Get-InlineXamlEntries | Where-Object { $_.VarName -eq 'dlgXaml' } | Select-Object -First 1
            [xml]$doc = $dlgEntry.XmlText
            $subWin = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
            try {
                Apply-WindowTheme $subWin 'Dark'
                $darkPal = Get-ThemePalette 'Dark'
                foreach ($k in $script:ExpectedBrushKeys) {
                    Assert-True ($subWin.Resources.Contains($k)) ("Sub-window missing Dark brush key {0}" -f $k)
                }
                Assert-Equal (Get-BrushHex $subWin.Background) $darkPal['BrushWindowBg'].ToUpper() 'Sub-window Background did not update to Dark'
            } finally {
                $subWin.Close()
            }
        }

        Invoke-TestCase -Id 'T1-F2-07' -TierNum 1 -Area 'F2' -Name 'Theme-aware badge functions (Set-OptBadge, Scheduler, Defender)' -Body {
            Ensure-Harness
            & {
                function Get-ScheduledTask { param($TaskName, $ErrorAction) return $null }
                function Get-MpComputerStatus { param($ErrorAction) return [PSCustomObject]@{ RealTimeProtectionEnabled = $true } }

                Apply-AppTheme 'Light'
                Set-OptBadge $ChkExplorer $false
                Set-OptBadge $ChkExplorer $true
                Update-SchedulerStatus
                Update-DefenderStatus | Out-Null

                Apply-AppTheme 'Dark'
                Set-OptBadge $ChkExplorer $false
                Assert-True ($ChkExplorer.Foreground -is [System.Windows.Media.SolidColorBrush]) 'Unapplied badge Foreground not SolidColorBrush'
                $lum = Get-ColorLuminance $ChkExplorer.Foreground.Color
                Assert-True ((Get-BrushHex $ChkExplorer.Foreground) -ne '#0F172A') 'Set-OptBadge hardcoded #0F172A in Dark mode'
                Assert-True ($lum -ge 400) ("Dark unapplied badge luminance too low: {0}" -f $lum)

                Set-OptBadge $ChkExplorer $true
                Assert-True ((Get-BrushHex $ChkExplorer.Foreground) -ne '#0F172A') 'Applied badge hardcoded #0F172A'

                Update-SchedulerStatus
                Assert-True ($SyncHash.TxtSchedStatus.Foreground -is [System.Windows.Media.SolidColorBrush]) 'TxtSchedStatus Foreground not brush'
                Update-DefenderStatus | Out-Null
                Assert-True ($TxtDefenderStatus.Foreground -is [System.Windows.Media.SolidColorBrush]) 'TxtDefenderStatus Foreground not brush'
            }
            Apply-AppTheme 'Light'
        }

        # --- F3 (6 tests) ---
        Invoke-TestCase -Id 'T1-F3-01' -TierNum 1 -Area 'F3' -Name 'BtnExportProfile & BtnImportProfile binding & ActionButtons' -Body {
            Ensure-Harness
            Assert-NotNull ($script:window.FindName('BtnExportProfile')) 'BtnExportProfile missing in XAML'
            Assert-NotNull ($script:window.FindName('BtnImportProfile')) 'BtnImportProfile missing in XAML'
            Assert-NotNull $SyncHash.BtnExportProfile 'BtnExportProfile missing in $SyncHash'
            Assert-NotNull $SyncHash.BtnImportProfile 'BtnImportProfile missing in $SyncHash'
            Assert-True ($SyncHash.ActionButtons -contains $SyncHash.BtnExportProfile) 'BtnExportProfile not in ActionButtons'
            Assert-True ($SyncHash.ActionButtons -contains $SyncHash.BtnImportProfile) 'BtnImportProfile not in ActionButtons'
        }

        Invoke-TestCase -Id 'T1-F3-02' -TierNum 1 -Area 'F3' -Name 'Export-UserProfile schema & UTF-8 output' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Export-UserProfile' -ErrorAction SilentlyContinue) 'Export-UserProfile undefined'
            Apply-AppTheme 'Dark'
            $CmbScale.SelectedIndex = 2
            $CmbDnsProvider.SelectedIndex = 1
            $ChkRestorePoint.IsChecked = $true
            $ChkWsl2.IsChecked = $true
            $ChkUltimatePower.IsChecked = $true
            $ChkVisualPerf.IsChecked = $true
            if ($script:AppCheckboxes.Count -ge 2) {
                $script:AppCheckboxes[0].IsChecked = $true
                $script:AppCheckboxes[1].IsChecked = $false
            }
            $tmpProf = Join-Path $script:TestTempDir 't1_f3_02_profile.json'
            $ok = Export-UserProfile $tmpProf
            Assert-True ([bool]$ok) 'Export-UserProfile did not return $true'
            Assert-True (Test-Path $tmpProf) 'Exported profile file missing'
            $p = Get-Content -Path $tmpProf -Raw -Encoding UTF8 | ConvertFrom-Json
            Assert-Equal $p.ProfileVersion '7.1' 'ProfileVersion mismatch'
            Assert-Equal $p.AppVersion $script:AppVersion 'AppVersion mismatch'
            Assert-True (-not [string]::IsNullOrWhiteSpace($p.ExportedAt)) 'ExportedAt missing'
            Assert-Equal $p.AppTheme 'Dark' 'AppTheme mismatch'
            Assert-Equal ([int]$p.ScaleIndex) 2 'ScaleIndex mismatch'
            Assert-Equal ([int]$p.DnsIndex) 1 'DnsIndex mismatch'
            Assert-Equal ([bool]$p.Wsl2) $true 'Wsl2 mismatch'
            Assert-Equal ([bool]$p.UltimatePower) $true 'UltimatePower mismatch'
            Assert-Equal ([bool]$p.VisualPerf) $true 'VisualPerf mismatch'
            Assert-True ($null -ne $p.PSObject.Properties['CheckedApps']) 'CheckedApps property missing'
        }

        Invoke-TestCase -Id 'T1-F3-03' -TierNum 1 -Area 'F3' -Name 'Import-UserProfile applies valid profile' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Import-UserProfile' -ErrorAction SilentlyContinue) 'Import-UserProfile undefined'
            $tmpProf = Join-Path $script:TestTempDir 't1_f3_03_profile.json'
            Apply-AppTheme 'Dark'
            $CmbScale.SelectedIndex = 3
            $CmbDnsProvider.SelectedIndex = 1
            $ChkPowerGame.IsChecked = $true
            $ChkMouseNoAccel.IsChecked = $true
            $ChkUsbNoSuspend.IsChecked = $true
            Export-UserProfile $tmpProf | Out-Null

            # Mutate to opposite values
            Apply-AppTheme 'Light'
            $CmbScale.SelectedIndex = 0
            $CmbDnsProvider.SelectedIndex = 0
            $ChkPowerGame.IsChecked = $false
            $ChkMouseNoAccel.IsChecked = $false
            $ChkUsbNoSuspend.IsChecked = $false
            foreach ($cb in $script:AppCheckboxes) { $cb.IsChecked = $false }

            $ok = Import-UserProfile $tmpProf
            Assert-True ([bool]$ok) 'Import-UserProfile did not return $true'
            Assert-Equal $script:CurrentAppTheme 'Dark' 'Imported AppTheme not applied'
            Assert-Equal $CmbScale.SelectedIndex 3 'Imported ScaleIndex not applied'
            Assert-Equal $CmbDnsProvider.SelectedIndex 1 'Imported DnsIndex not applied'
            Assert-Equal ([bool]$ChkPowerGame.IsChecked) $true 'Imported PowerGame not applied'
            Assert-Equal ([bool]$ChkMouseNoAccel.IsChecked) $true 'Imported MouseNoAccel not applied'
            Assert-Equal ([bool]$ChkUsbNoSuspend.IsChecked) $true 'Imported UsbNoSuspend not applied'
        }

        Invoke-TestCase -Id 'T1-F3-04' -TierNum 1 -Area 'F3' -Name 'Lossless Export -> Import round-trip equivalence' -Body {
            Ensure-Harness
            Apply-AppTheme 'Dark'
            $CmbScale.SelectedIndex = 4
            $CmbDnsProvider.SelectedIndex = 1
            $ChkExplorer.IsChecked = $true
            $ChkCleanup.IsChecked = $false
            $ChkDisableMpo.IsChecked = $true
            $ChkBlockWuReboot.IsChecked = $true
            for ($i = 0; $i -lt $script:AppCheckboxes.Count; $i++) {
                $script:AppCheckboxes[$i].IsChecked = (($i % 2) -eq 0)
            }
            $profA  = Join-Path $script:TestTempDir 'rt_a.json'
            $profA2 = Join-Path $script:TestTempDir 'rt_a2.json'
            Assert-True (Export-UserProfile $profA) 'First export failed'

            # Flip to state B
            Apply-AppTheme 'Light'
            $CmbScale.SelectedIndex = 0
            $CmbDnsProvider.SelectedIndex = 0
            $ChkExplorer.IsChecked = $false
            $ChkCleanup.IsChecked = $true
            $ChkDisableMpo.IsChecked = $false
            $ChkBlockWuReboot.IsChecked = $false
            foreach ($cb in $script:AppCheckboxes) { $cb.IsChecked = $false }

            Assert-True (Import-UserProfile $profA) 'Import A failed'
            Assert-True (Export-UserProfile $profA2) 'Re-export A2 failed'

            $objA  = Get-Content -Path $profA -Raw -Encoding UTF8 | ConvertFrom-Json
            $objA2 = Get-Content -Path $profA2 -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($prop in $objA.PSObject.Properties) {
                if ($prop.Name -eq 'ExportedAt') { continue }
                if ($prop.Name -eq 'CheckedApps') {
                    Assert-Equal ((@($objA.CheckedApps) | Sort-Object) -join ',') ((@($objA2.CheckedApps) | Sort-Object) -join ',') 'CheckedApps drift in round-trip'
                } else {
                    Assert-Equal $objA2.($prop.Name) $prop.Value ("Field '{0}' drifted in round-trip" -f $prop.Name)
                }
            }
        }

        Invoke-TestCase -Id 'T1-F3-05' -TierNum 1 -Area 'F3' -Name 'AppTheme config persistence in Save-UserConfig / Load-UserConfig' -Body {
            Ensure-Harness
            Apply-AppTheme 'Dark' | Out-Null
            Save-UserConfig | Out-Null
            $savedJson = Get-Content -Path $script:ConfigFilePath -Raw -Encoding UTF8 | ConvertFrom-Json
            Assert-Equal $savedJson.AppTheme 'Dark' 'Saved optimizer_config.json missing AppTheme=Dark'
            Apply-AppTheme 'Light' | Out-Null
            Load-UserConfig -silent $true | Out-Null
            Assert-Equal $script:CurrentAppTheme 'Dark' 'Load-UserConfig did not restore Dark AppTheme'
        }

        Invoke-TestCase -Id 'T1-F3-06' -TierNum 1 -Area 'F3' -Name 'Profile import refreshes badges & logs summary' -Body {
            Ensure-Harness
            $tmpProf = Join-Path $script:TestTempDir 't1_f3_06_profile.json'
            Export-UserProfile $tmpProf | Out-Null

            $origBadges = (Get-Item Function:\Update-OptimizationStatusBadges).ScriptBlock
            $origLog    = (Get-Item Function:\Write-UiLog).ScriptBlock
            $script:SpyBadgeCalled = 0
            $script:SpyLogMsgs = New-Object System.Collections.ArrayList
            try {
                Set-Item Function:\script:Update-OptimizationStatusBadges -Value { $script:SpyBadgeCalled++ }
                Set-Item Function:\script:Write-UiLog -Value { param($msg) [void]$script:SpyLogMsgs.Add([string]$msg) }
                $ok = Import-UserProfile $tmpProf
                Assert-True ([bool]$ok) 'Import-UserProfile returned false'
                Assert-True ($script:SpyBadgeCalled -ge 1) 'Update-OptimizationStatusBadges not called on Import-UserProfile'
                Assert-True ($script:SpyLogMsgs.Count -ge 1) 'Write-UiLog not called on Import-UserProfile'
            } finally {
                Set-Item Function:\script:Update-OptimizationStatusBadges -Value $origBadges
                Set-Item Function:\script:Write-UiLog -Value $origLog
            }
        }

        # --- F4 (6 tests) ---
        Invoke-TestCase -Id 'T1-F4-01' -TierNum 1 -Area 'F4' -Name 'BtnServiceManager & RevServiceOpt binding + $svcXaml load' -Body {
            Ensure-Harness
            Assert-NotNull ($script:window.FindName('BtnServiceManager')) 'BtnServiceManager missing in XAML'
            Assert-NotNull $SyncHash.BtnServiceManager 'BtnServiceManager missing in $SyncHash'
            Assert-True ($SyncHash.ActionButtons -contains $SyncHash.BtnServiceManager) 'BtnServiceManager missing in ActionButtons'
            $revSvc = $script:window.FindName('RevServiceOpt')
            Assert-NotNull $revSvc 'RevServiceOpt missing in XAML'
            Assert-True ($revCheckboxes -contains $revSvc) 'RevServiceOpt missing in $revCheckboxes'

            $svcEnt = Get-InlineXamlEntries | Where-Object { $_.VarName -eq 'svcXaml' } | Select-Object -First 1
            Assert-NotNull $svcEnt '$svcXaml missing in 06_Tab4_Maintenance.ps1'
            [xml]$doc = $svcEnt.XmlText
            $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
            try {
                Assert-True ($w -is [System.Windows.Window]) '$svcXaml did not load as Window'
                $names = [regex]::Matches($svcEnt.XmlText, 'x:Name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
                Assert-True ($names.Count -ge 4) 'Service manager XAML missing expected interactive controls'
            } finally {
                $w.Close()
            }
        }

        Invoke-TestCase -Id 'T1-F4-02' -TierNum 1 -Area 'F4' -Name 'Get-ManagedServiceCatalog contract' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Get-ManagedServiceCatalog' -ErrorAction SilentlyContinue) 'Get-ManagedServiceCatalog undefined'
            $cat = @(Get-ManagedServiceCatalog)
            Assert-True ($cat.Count -ge 3) ("Catalog too small: {0}" -f $cat.Count)
            $forbidden = @('RpcSs', 'WinDefend', 'lsass', 'EventLog', 'DcomLaunch')
            foreach ($item in $cat) {
                Assert-True (-not [string]::IsNullOrWhiteSpace($item.Name)) 'Catalog item missing Name'
                Assert-True (-not [string]::IsNullOrWhiteSpace($item.DisplayName)) 'Catalog item missing DisplayName'
                Assert-True (-not [string]::IsNullOrWhiteSpace($item.Category)) 'Catalog item missing Category'
                Assert-True (@('Automatic', 'Manual', 'Disabled') -contains $item.RecommendedStartType) ("Invalid RecommendedStartType: {0}" -f $item.RecommendedStartType)
                Assert-True (-not [string]::IsNullOrWhiteSpace($item.SafetyNote)) 'Catalog item missing SafetyNote'
                Assert-True ($forbidden -notcontains $item.Name) ("Critical OS service found in catalog: {0}" -f $item.Name)
            }
        }

        Invoke-TestCase -Id 'T1-F4-03' -TierNum 1 -Area 'F4' -Name 'Invoke-ServiceLightweightApply -DryRun execution' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Invoke-ServiceLightweightApply' -ErrorAction SilentlyContinue) 'Invoke-ServiceLightweightApply undefined'
            $cat = @(Get-ManagedServiceCatalog | Select-Object -First 2)
            $res = Invoke-ServiceLightweightApply -Services $cat -DryRun
            Assert-NotNull $res 'DryRun returned null'
            Assert-True ($null -ne $res.PSObject.Properties['Applied']) 'Missing Applied property'
            Assert-True ($null -ne $res.PSObject.Properties['Skipped']) 'Missing Skipped property'
            Assert-True ($null -ne $res.PSObject.Properties['BackedUp']) 'Missing BackedUp property'
        }

        Invoke-TestCase -Id 'T1-F4-04' -TierNum 1 -Area 'F4' -Name 'Invoke-ServiceLightweightApply callback & ServiceBackup no-overwrite' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'SysMain'    = [PSCustomObject]@{ Name = 'SysMain'; StartType = 'Automatic'; Status = 'Running' }
                'MapsBroker' = [PSCustomObject]@{ Name = 'MapsBroker'; StartType = 'Manual'; Status = 'Stopped' }
            }
            $mockReg = @{}
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore $mockReg -Action {
                $targets = @(
                    [PSCustomObject]@{ Name = 'SysMain'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'MapsBroker'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' }
                )
                $cbLog = New-Object System.Collections.ArrayList
                $cmd = Get-Command 'Invoke-ServiceLightweightApply'
                $bakPath = 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup'
                if ($cmd.Parameters.ContainsKey('ServiceAction')) {
                    $cb = { param($svcName, $targetType) [void]$cbLog.Add("$svcName=$targetType"); Set-Service -Name $svcName -StartupType $targetType }
                    $r1 = Invoke-ServiceLightweightApply -Services $targets -BackupRegistryPath $bakPath -ServiceAction $cb
                    Assert-True ($cbLog.Count -ge 2) 'Injectable ServiceAction callback was not invoked'
                } else {
                    $r1 = Invoke-ServiceLightweightApply -Services $targets -BackupRegistryPath $bakPath
                }
                Assert-True ($mockReg.ContainsKey($bakPath)) 'ServiceBackup registry key was not created'
                Assert-Equal $mockReg[$bakPath]['SysMain'] 'Automatic' 'SysMain original StartType not backed up'
                Assert-Equal $mockReg[$bakPath]['MapsBroker'] 'Manual' 'MapsBroker original StartType not backed up'

                # Second apply must NOT overwrite original Automatic/Manual with Disabled
                if ($cmd.Parameters.ContainsKey('ServiceAction')) {
                    $null = Invoke-ServiceLightweightApply -Services $targets -BackupRegistryPath $bakPath -ServiceAction $cb
                } else {
                    $null = Invoke-ServiceLightweightApply -Services $targets -BackupRegistryPath $bakPath
                }
                Assert-Equal $mockReg[$bakPath]['SysMain'] 'Automatic' 'ServiceBackup overwrote original SysMain StartType on 2nd run'
            }
        }

        Invoke-TestCase -Id 'T1-F4-05' -TierNum 1 -Area 'F4' -Name 'Tab 3 RevServiceOpt symmetry restores original StartType' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'SysMain'    = [PSCustomObject]@{ Name = 'SysMain'; StartType = 'Disabled'; Status = 'Stopped' }
                'MapsBroker' = [PSCustomObject]@{ Name = 'MapsBroker'; StartType = 'Disabled'; Status = 'Stopped' }
            }
            $mockReg = @{
                'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup' = @{
                    'SysMain'    = 'Automatic'
                    'MapsBroker' = 'Manual'
                }
            }
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore $mockReg -Action {
                foreach ($cb in $revCheckboxes) { $cb.IsChecked = $false }
                $revSvc = $script:window.FindName('RevServiceOpt')
                $revSvc.IsChecked = $true
                Invoke-ButtonClick $SyncHash.BtnRestore
                Assert-Equal $mockSvcs['SysMain'].StartType 'Automatic' 'RevServiceOpt failed to restore SysMain to Automatic'
                Assert-Equal $mockSvcs['MapsBroker'].StartType 'Manual' 'RevServiceOpt failed to restore MapsBroker to Manual'
            }
        }

        Invoke-TestCase -Id 'T1-F4-06' -TierNum 1 -Area 'F4' -Name 'Service Manager async & CancelRequested support' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'SysMain'    = [PSCustomObject]@{ Name = 'SysMain'; StartType = 'Automatic' }
                'MapsBroker' = [PSCustomObject]@{ Name = 'MapsBroker'; StartType = 'Manual' }
                'DiagTrack'  = [PSCustomObject]@{ Name = 'DiagTrack'; StartType = 'Automatic' }
            }
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore @{} -Action {
                $targets = @(
                    [PSCustomObject]@{ Name = 'SysMain'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'MapsBroker'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'DiagTrack'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' }
                )
                $SyncHash.CancelRequested = $true
                $res = Invoke-ServiceLightweightApply -Services $targets -BackupRegistryPath 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup'
                $SyncHash.CancelRequested = $false
                Assert-Equal $mockSvcs['SysMain'].StartType 'Automatic' 'CancelRequested=True did not stop service apply'
                Assert-Equal $mockSvcs['DiagTrack'].StartType 'Automatic' 'CancelRequested=True still modified DiagTrack'
            }
        }

        # --- F5 (6 tests) ---
        Invoke-TestCase -Id 'T1-F5-01' -TierNum 1 -Area 'F5' -Name 'BtnFirewallManager & RevFirewallRules binding + $fwXaml load' -Body {
            Ensure-Harness
            Assert-NotNull ($script:window.FindName('BtnFirewallManager')) 'BtnFirewallManager missing in XAML'
            Assert-NotNull $SyncHash.BtnFirewallManager 'BtnFirewallManager missing in $SyncHash'
            Assert-True ($SyncHash.ActionButtons -contains $SyncHash.BtnFirewallManager) 'BtnFirewallManager missing in ActionButtons'
            $revFw = $script:window.FindName('RevFirewallRules')
            Assert-NotNull $revFw 'RevFirewallRules missing in XAML'
            Assert-True ($revCheckboxes -contains $revFw) 'RevFirewallRules missing in $revCheckboxes'

            $fwEnt = Get-InlineXamlEntries | Where-Object { $_.VarName -eq 'fwXaml' } | Select-Object -First 1
            Assert-NotNull $fwEnt '$fwXaml missing in 07_Tab5_BackupUtils.ps1'
            [xml]$doc = $fwEnt.XmlText
            $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
            try {
                Assert-True ($w -is [System.Windows.Window]) '$fwXaml did not load as Window'
            } finally {
                $w.Close()
            }
        }

        Invoke-TestCase -Id 'T1-F5-02' -TierNum 1 -Area 'F5' -Name 'Test-ValidPortSpec happy-path single & range ports' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Test-ValidPortSpec' -ErrorAction SilentlyContinue) 'Test-ValidPortSpec undefined'
            foreach ($p in @('80', '443', '3389', '8000-8080')) {
                Assert-True ([bool](Test-ValidPortSpec $p)) ("Expected valid port '{0}' to return True" -f $p)
            }
        }

        Invoke-TestCase -Id 'T1-F5-03' -TierNum 1 -Area 'F5' -Name 'Get-FirewallPresetCatalog contract' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Get-FirewallPresetCatalog' -ErrorAction SilentlyContinue) 'Get-FirewallPresetCatalog undefined'
            $cat = @(Get-FirewallPresetCatalog)
            Assert-True ($cat.Count -ge 2) ("Firewall preset catalog too small: {0}" -f $cat.Count)
            foreach ($p in $cat) {
                $rName = if ($p.PSObject.Properties['Name']) { $p.Name } else { $p.RuleName }
                Assert-True ($rName -like 'Win11Opt_*') ("Preset rule name must start with Win11Opt_: {0}" -f $rName)
                Assert-True (@('Block', 'Allow') -contains $p.Action) ("Invalid preset Action: {0}" -f $p.Action)
                Assert-True (-not [string]::IsNullOrWhiteSpace($p.Direction)) 'Preset missing Direction'
                Assert-True (-not [string]::IsNullOrWhiteSpace($p.Protocol)) 'Preset missing Protocol'
            }
        }

        Invoke-TestCase -Id 'T1-F5-04' -TierNum 1 -Area 'F5' -Name 'Invoke-FirewallRuleOperation -DryRun (Add/Enable/Disable/Remove)' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Invoke-FirewallRuleOperation' -ErrorAction SilentlyContinue) 'Invoke-FirewallRuleOperation undefined'
            foreach ($act in @('Add', 'Enable', 'Disable', 'Remove')) {
                $r = Invoke-FirewallRuleOperation -Action $act -Name 'Win11Opt_DryTest' -Direction 'Inbound' -Protocol 'TCP' -Port '445' -RuleAction 'Block' -DryRun
                Assert-NotNull $r ("DryRun {0} returned null" -f $act)
                $rName = if ($r.PSObject.Properties['Name']) { $r.Name } elseif ($r.PSObject.Properties['RuleName']) { $r.RuleName } else { '' }
                Assert-True ($rName -like 'Win11Opt_*') ("DryRun {0} did not enforce Win11Opt_ prefix" -f $act)
                if ($r.PSObject.Properties['Group']) {
                    Assert-Equal $r.Group 'Win11_Optimizer_Pro' ("DryRun {0} Group mismatch" -f $act)
                }
            }
        }

        Invoke-TestCase -Id 'T1-F5-05' -TierNum 1 -Area 'F5' -Name 'Invoke-FirewallRuleOperation injectable callback / shim execution' -Body {
            Ensure-Harness
            $mockFw = @{}
            Invoke-InShimmedScope -FirewallStore $mockFw -Action {
                $cmd = Get-Command 'Invoke-FirewallRuleOperation'
                $cbCalls = New-Object System.Collections.ArrayList
                if ($cmd.Parameters.ContainsKey('RuleActionCallback')) {
                    $cb = { param($meta) [void]$cbCalls.Add($meta) }
                    $r = Invoke-FirewallRuleOperation -Action 'Add' -Name 'Win11Opt_Port445' -Direction 'Inbound' -Protocol 'TCP' -Port '445' -RuleAction 'Block' -RuleActionCallback $cb
                    Assert-True ($cbCalls.Count -eq 1) 'Injectable firewall callback not invoked'
                } elseif ($cmd.Parameters.ContainsKey('Callback')) {
                    $cb = { param($meta) [void]$cbCalls.Add($meta) }
                    $r = Invoke-FirewallRuleOperation -Action 'Add' -Name 'Win11Opt_Port445' -Direction 'Inbound' -Protocol 'TCP' -Port '445' -RuleAction 'Block' -Callback $cb
                    Assert-True ($cbCalls.Count -eq 1) 'Injectable firewall callback not invoked'
                } else {
                    $r = Invoke-FirewallRuleOperation -Action 'Add' -Name 'Win11Opt_Port445' -Direction 'Inbound' -Protocol 'TCP' -Port '445' -RuleAction 'Block'
                    Assert-True ($mockFw.ContainsKey('Win11Opt_Port445')) 'Win11Opt_Port445 not added to mocked firewall store'
                    Assert-Equal $mockFw['Win11Opt_Port445'].Group 'Win11_Optimizer_Pro' 'Group mismatch'
                    Assert-Equal $mockFw['Win11Opt_Port445'].LocalPort '445' 'Port mismatch'
                }
            }
        }

        Invoke-TestCase -Id 'T1-F5-06' -TierNum 1 -Area 'F5' -Name 'Tab 3 RevFirewallRules symmetry removes Win11Opt_* rules' -Body {
            Ensure-Harness
            $mockFw = @{
                'Win11Opt_BlockSMB' = [PSCustomObject]@{ Name = 'Win11Opt_BlockSMB'; Group = 'Win11_Optimizer_Pro'; Enabled = 'True'; Direction = 'Inbound'; Action = 'Block' }
                'Win11Opt_Test'     = [PSCustomObject]@{ Name = 'Win11Opt_Test'; Group = 'Win11_Optimizer_Pro'; Enabled = 'True'; Direction = 'Inbound'; Action = 'Block' }
            }
            Invoke-InShimmedScope -FirewallStore $mockFw -Action {
                foreach ($cb in $revCheckboxes) { $cb.IsChecked = $false }
                $revFw = $script:window.FindName('RevFirewallRules')
                $revFw.IsChecked = $true
                Invoke-ButtonClick $SyncHash.BtnRestore
                Assert-True (-not $mockFw.ContainsKey('Win11Opt_BlockSMB')) 'Win11Opt_BlockSMB was not removed by RevFirewallRules'
                Assert-True (-not $mockFw.ContainsKey('Win11Opt_Test')) 'Win11Opt_Test was not removed by RevFirewallRules'
            }
        }

        # --- F6 (6 tests) ---
        Invoke-TestCase -Id 'T1-F6-01' -TierNum 1 -Area 'F6' -Name 'Test-Path guard before Set-ItemProperty in 03_ & 05_' -Body {
            $unguarded = New-Object System.Collections.ArrayList
            foreach ($rel in @('src\03_Tab1_SystemOpt.ps1', 'src\05_Tab3_SecurityRestore.ps1')) {
                $full = Join-Path $WorkspaceRoot $rel
                $astInfo = Test-Ps51Ast $full
                $setCmds = @($astInfo.Ast.FindAll({
                    param($n)
                    $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-ItemProperty'
                }, $true))

                foreach ($sc in $setCmds) {
                    $pathArg = $null
                    for ($i = 1; $i -lt $sc.CommandElements.Count; $i++) {
                        $el = $sc.CommandElements[$i]
                        if ($el -is [System.Management.Automation.Language.CommandParameterAst] -and $el.ParameterName -eq 'Path') {
                            if ($null -ne $el.Argument) { $pathArg = $el.Argument.Extent.Text }
                            elseif ($i + 1 -lt $sc.CommandElements.Count) { $pathArg = $sc.CommandElements[$i + 1].Extent.Text }
                            break
                        }
                    }
                    if ([string]::IsNullOrWhiteSpace($pathArg)) { continue }

                    # Check enclosing IfStatement or preceding statements in same block/parent blocks for Test-Path <pathArg>
                    $guarded = Test-SetItemPropertyGuarded -SetCmd $sc -PathArg $pathArg
                    if (-not $guarded) {
                        [void]$unguarded.Add(("{0}:L{1} Set-ItemProperty -Path {2}" -f $rel, $sc.Extent.StartLineNumber, $pathArg))
                    }
                }
            }
            Assert-True ($unguarded.Count -eq 0) ("Unguarded Set-ItemProperty calls: {0}" -f ($unguarded -join '; '))
        }

        Invoke-TestCase -Id 'T1-F6-02' -TierNum 1 -Area 'F6' -Name 'Start-BackgroundTask error-stream logging & Runspace cleanup' -Body {
            Ensure-Harness
            $SyncHash.LogBuffer.Clear()
            $probeErr = 'NONTERM_STREAM_PROBE_' + [Guid]::NewGuid().ToString('N')
            $probeThrow = 'TERM_THROW_PROBE_' + [Guid]::NewGuid().ToString('N')
            $sb = [scriptblock]::Create(@"
                Write-Error "$probeErr"
                throw "$probeThrow"
"@)
            Start-BackgroundTask -ScriptBlock $sb
            Wait-BackgroundTaskComplete -TimeoutMs 15000

            Assert-Equal $SyncHash.IsRunning $false 'IsRunning remained True after failing background task'
            Assert-Equal $SyncHash.BtnApply.IsEnabled $true 'ActionButtons not re-enabled after failing task'
            Assert-Equal $SyncHash.BtnCancelTask.IsEnabled $false 'BtnCancelTask remained enabled'

            $allLogs = $SyncHash.LogBuffer -join "`n"
            Assert-Contains $allLogs $probeErr 'Non-terminating error stream was silently swallowed'
            Assert-Contains $allLogs $probeThrow 'Terminating EndInvoke error was silently swallowed'
        }

        Invoke-TestCase -Id 'T1-F6-03' -TierNum 1 -Area 'F6' -Name 'Dispatcher shutdown & null guards in UI/logging helpers' -Body {
            Ensure-Harness
            $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
            $ps = [powershell]::Create(); $ps.Runspace = $rs
            [void]$ps.AddScript({
                Add-Type -AssemblyName PresentationFramework, WindowsBase
                $w = New-Object System.Windows.Window
                $w.Dispatcher.InvokeShutdown()
                return $w
            })
            $shutWin = $ps.Invoke()[0]
            $origWin = $SyncHash.Window
            try {
                $SyncHash.Window = $shutWin
                Write-UiLog 'ShutdownDispatcherLogProbe'
                Set-UiProgress 42 'ShutdownProbe'
                Set-ActionButtonsEnabled $true
                Refresh-LogView

                $SyncHash.Window = $null
                Write-UiLog 'NullWindowLogProbe'
                Set-UiProgress 55 'NullProbe'
                Set-ActionButtonsEnabled $true
                Refresh-LogView

                $fileTxt = Get-Content -Path $SyncHash.LogFilePath -Raw -Encoding UTF8
                Assert-Contains $fileTxt 'ShutdownDispatcherLogProbe' 'File log did not record during shutdown Dispatcher'
                Assert-Contains $fileTxt 'NullWindowLogProbe' 'File log did not record during null Window'
            } finally {
                $SyncHash.Window = $origWin
                try { $ps.Dispose() } catch {}
                try { $rs.Close(); $rs.Dispose() } catch {}
            }
        }

        Invoke-TestCase -Id 'T1-F6-04' -TierNum 1 -Area 'F6' -Name 'LargeFileFinder uses Write-UiLog & excludes ReparsePoint' -Body {
            $tab5Path = Join-Path $WorkspaceRoot 'src\07_Tab5_BackupUtils.ps1'
            $txt = [System.IO.File]::ReadAllText($tab5Path, [System.Text.Encoding]::UTF8)
            Assert-True ($txt -match 'ReparsePoint') '07_Tab5_BackupUtils.ps1 does not check ReparsePoint in LargeFileFinder'
            # Verify BtnLfDelete does not bypass Write-UiLog with raw TxtLog.AppendText
            $mLf = [regex]::Match($txt, '(?s)BtnLargeFileFinder\.Add_Click\(\{.*?\r?\n\}\)')
            Assert-True $mLf.Success 'Could not locate BtnLargeFileFinder handler'
            Assert-True ($mLf.Value -notmatch '\$SyncHash\.TxtLog\.AppendText') 'LargeFileFinder still writes raw TxtLog.AppendText instead of Write-UiLog'
            Assert-True ($mLf.Value -match 'Write-UiLog') 'LargeFileFinder delete handler does not call Write-UiLog'
        }

        Invoke-TestCase -Id 'T1-F6-05' -TierNum 1 -Area 'F6' -Name 'Ping disposal guaranteed in try/finally' -Body {
            $tab5Path = Join-Path $WorkspaceRoot 'src\07_Tab5_BackupUtils.ps1'
            $astInfo = Test-Ps51Ast $tab5Path
            $tryNodes = @($astInfo.Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.TryStatementAst] }, $true))
            $pingFinallyOk = $false
            foreach ($tn in $tryNodes) {
                if ($null -ne $tn.Finally -and ($tn.Body.Extent.Text -match 'NetworkInformation\.Ping' -or $tn.Body.Extent.Text -match '\$pinger\.Send') -and $tn.Finally.Extent.Text -match '\.Dispose\(\)') {
                    $pingFinallyOk = $true
                    break
                }
            }
            Assert-True $pingFinallyOk 'Ping.Dispose() is not inside a try/finally block in 07_Tab5_BackupUtils.ps1'
        }

        Invoke-TestCase -Id 'T1-F6-06' -TierNum 1 -Area 'F6' -Name 'Host OS Zero-Mutation Invariant after Tier 1' -Body {
            $post = Get-HostOsSnapshot
            Assert-ZeroHostMutation -Pre $script:PreSnapshot -Post $post
        }
    }

    # ==========================================================================
    # TIER 2 — Boundary, Corner & Negative Cases (36 Tests: 6 per Area F1-F6)
    # ==========================================================================
    if ($Tier -eq '2' -or $Tier -eq 'All') {
        Write-Host "`n=== TIER 2: Boundary, Corner & Negative Cases ===" -ForegroundColor Cyan

        # --- F1 (6 tests) ---
        Invoke-TestCase -Id 'T2-F1-01' -TierNum 2 -Area 'F1' -Name 'BOM detector catches missing BOM (negative probe)' -Body {
            $noBomFile = Join-Path $script:TestTempDir 'no_bom_probe.ps1'
            [System.IO.File]::WriteAllText($noBomFile, 'Write-Output "hello"', (New-Object System.Text.UTF8Encoding($false)))
            Assert-Equal (Test-Utf8Bom $noBomFile) $false 'BOM detector failed to reject BOM-less UTF-8 file'
        }

        Invoke-TestCase -Id 'T2-F1-02' -TierNum 2 -Area 'F1' -Name 'PS 5.1 AST & PS 7+ scanner catches forbidden syntax' -Body {
            $probes = @(
                ('$x = $a ' + '?' + '? "fallback"'),
                ('$x ' + '?' + '?= "fallback"'),
                ('Write-Output 1 ' + '&' + '& Write-Output 2'),
                ('$y = ($true) ' + '?' + ' 1 : 2'),
                ('"{}" | ConvertFrom-Json ' + '-AsHashtable')
            )
            foreach ($pr in $probes) {
                $v = Find-ForbiddenPs7Syntax -FilePath 'probe.ps1' -ContentOverride $pr
                Assert-True ($v.Count -ge 1) ("Scanner missed forbidden PS7+ syntax probe: {0}" -f $pr)
            }
        }

        Invoke-TestCase -Id 'T2-F1-03' -TierNum 2 -Area 'F1' -Name 'build.ps1 XAML regex captures arbitrary $\w+Xaml' -Body {
            $bText = [System.IO.File]::ReadAllText((Join-Path $WorkspaceRoot 'build.ps1'), [System.Text.Encoding]::UTF8)
            $mPat = [regex]::Match($bText, "\`$xMatches\s*=\s*\[regex\]::Matches\([^\r\n]+,\s*'([^']+)'\)")
            Assert-True $mPat.Success 'Could not extract XAML regex from build.ps1'
            $pat = $mPat.Groups[1].Value.Replace('`$', '$')
            $synthetic = @(
                '[xml]$xaml = @"' + "`r`n" + '<Window/>' + "`r`n" + '"@',
                '[xml]$dlgXaml = @"' + "`r`n" + '<Window/>' + "`r`n" + '"@',
                '[xml]$procXaml = @"' + "`r`n" + '<Window/>' + "`r`n" + '"@',
                '[xml]$lfXaml = @"' + "`r`n" + '<Window/>' + "`r`n" + '"@',
                '[xml]$svcXaml = @"' + "`r`n" + '<Window/>' + "`r`n" + '"@',
                '[xml]$fwXaml = @"' + "`r`n" + '<Window/>' + "`r`n" + '"@',
                '[xml]$customExtraXaml = @"' + "`r`n" + '<Window/>' + "`r`n" + '"@'
            ) -join "`r`n"
            $cnt = ([regex]::Matches($synthetic, $pat)).Count
            Assert-Equal $cnt 7 ("Expected build.ps1 XAML regex to match all 7 windows, matched {0}" -f $cnt)
        }

        Invoke-TestCase -Id 'T2-F1-04' -TierNum 2 -Area 'F1' -Name 'Get-Ctrl throws descriptive error on missing control' -Body {
            Ensure-Harness
            $threw = $false
            try {
                Get-Ctrl 'NonExistentControlXYZ' | Out-Null
            } catch {
                $threw = $true
                Assert-Contains $_.Exception.Message 'NonExistentControlXYZ' 'Error message omitted missing control name'
            }
            Assert-True $threw 'Get-Ctrl did not throw on missing control'
        }

        Invoke-TestCase -Id 'T2-F1-05' -TierNum 2 -Area 'F1' -Name 'Malformed apps.json fallback resilience' -Body {
            Ensure-Harness
            $origAppsPath = $script:AppsJsonPath
            $badApps = Join-Path $script:TestTempDir 'bad_apps.json'
            [System.IO.File]::WriteAllText($badApps, '{bad json', [System.Text.Encoding]::UTF8)
            try {
                $script:AppsJsonPath = $badApps
                Initialize-AppCheckboxes
                Assert-Equal $script:AppCheckboxes.Count 12 'Fallback did not load all 12 default apps'
                Assert-True (-not [string]::IsNullOrWhiteSpace($TxtAppSourceInfo.Text)) 'TxtAppSourceInfo not updated on bad apps.json'
            } finally {
                $script:AppsJsonPath = $origAppsPath
                Initialize-AppCheckboxes
            }
        }

        Invoke-TestCase -Id 'T2-F1-06' -TierNum 2 -Area 'F1' -Name 'Version drift detection across all 8 files' -Body {
            $checks = @(
                @{ Path = 'build.ps1'; Bad = '7\.0\.0\.0' },
                @{ Path = 'SPEC.md'; Bad = '7\.0\.0\.0|v7\.0' },
                @{ Path = 'GEMINI.md'; Bad = '7\.0\.0\.0' },
                @{ Path = 'src\00_Init_And_Win32.ps1'; Bad = 'v7\.0' },
                @{ Path = 'src\01_MainWindow.xaml'; Bad = 'v7\.0' },
                @{ Path = 'src\02_Core_Engine.ps1'; Bad = 'v7\.0' },
                @{ Path = 'src\06_Tab4_Maintenance.ps1'; Bad = 'v6\.0|v7\.0' },
                @{ Path = 'src\07_Tab5_BackupUtils.ps1'; Bad = 'v7\.0' }
            )
            $hits = @()
            foreach ($c in $checks) {
                $txt = [System.IO.File]::ReadAllText((Join-Path $WorkspaceRoot $c.Path), [System.Text.Encoding]::UTF8)
                if ($txt -match $c.Bad) { $hits += $c.Path }
            }
            Assert-True ($hits.Count -eq 0) ("Stale version markers found in: {0}" -f ($hits -join ', '))
        }

        # --- F2 (6 tests) ---
        Invoke-TestCase -Id 'T2-F2-01' -TierNum 2 -Area 'F2' -Name 'Unknown / empty / null theme name handling' -Body {
            Ensure-Harness
            foreach ($bad in @('Neon', '', $null)) {
                Apply-AppTheme $bad | Out-Null
                Assert-Equal $script:CurrentAppTheme 'Light' ("Theme '{0}' did not fall back to Light" -f $bad)
            }
        }

        Invoke-TestCase -Id 'T2-F2-02' -TierNum 2 -Area 'F2' -Name 'Get-ThemeBrush missing key returns fallback hex' -Body {
            Ensure-Harness
            $b = Get-ThemeBrush 'BrushDoesNotExist' '#123456'
            Assert-True ($b -is [System.Windows.Media.SolidColorBrush]) 'Fallback not SolidColorBrush'
            Assert-Equal (Get-BrushHex $b) '#123456' 'Fallback color hex mismatch'
        }

        Invoke-TestCase -Id 'T2-F2-03' -TierNum 2 -Area 'F2' -Name 'Apply-WindowTheme with null window or invalid theme' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Apply-WindowTheme' -ErrorAction SilentlyContinue) 'Apply-WindowTheme undefined'
            Apply-WindowTheme $null 'Dark' | Out-Null
            $fresh = New-Object System.Windows.Window
            try {
                Apply-WindowTheme $fresh 'InvalidThemeName' | Out-Null
                $lightPal = Get-ThemePalette 'Light'
                foreach ($k in $script:ExpectedBrushKeys) {
                    Assert-True ($fresh.Resources.Contains($k)) ("Fresh window missing fallback key {0}" -f $k)
                }
                Assert-Equal (Get-BrushHex $fresh.Resources['BrushWindowBg']) $lightPal['BrushWindowBg'].ToUpper() 'Fresh window did not fall back to Light'
            } finally {
                $fresh.Close()
            }
        }

        Invoke-TestCase -Id 'T2-F2-04' -TierNum 2 -Area 'F2' -Name 'Apply-AppTheme when optional refresh functions undefined' -Body {
            Ensure-Harness
            $origDef = (Get-Item Function:\script:Update-DefenderStatus).ScriptBlock
            $origSch = (Get-Item Function:\script:Update-SchedulerStatus).ScriptBlock
            try {
                Remove-Item Function:\script:Update-DefenderStatus
                Remove-Item Function:\script:Update-SchedulerStatus
                Apply-AppTheme 'Dark' | Out-Null
                Assert-Equal $script:CurrentAppTheme 'Dark' 'Apply-AppTheme failed when optional helpers missing'
            } finally {
                Set-Item Function:\script:Update-DefenderStatus -Value $origDef
                Set-Item Function:\script:Update-SchedulerStatus -Value $origSch
                Apply-AppTheme 'Light' | Out-Null
            }
        }

        Invoke-TestCase -Id 'T2-F2-05' -TierNum 2 -Area 'F2' -Name 'Badge contrast invariant in Dark mode (02_, 04_, 05_)' -Body {
            Ensure-Harness
            Invoke-InShimmedScope -Action {
                function Get-ScheduledTask { param($TaskName, $ErrorAction) return $null }
                function Get-MpComputerStatus { param($ErrorAction) return [PSCustomObject]@{ RealTimeProtectionEnabled = $true } }
                function Get-Command {
                    param([string]$Name, $ErrorAction)
                    if ($Name -eq 'winget') { return $null }
                    return Microsoft.PowerShell.Core\Get-Command @PSBoundParameters
                }

                Apply-AppTheme 'Dark'

                Set-OptBadge $ChkExplorer $false
                Assert-True ((Get-BrushHex $ChkExplorer.Foreground) -ne '#0F172A') '02_ Set-OptBadge(false) hardcoded #0F172A in Dark mode'
                Assert-True ((Get-ColorLuminance $ChkExplorer.Foreground.Color) -ge 400) '02_ Set-OptBadge(false) unreadable in Dark mode'

                Set-OptBadge $ChkExplorer $true
                Assert-True ((Get-BrushHex $ChkExplorer.Foreground) -ne '#0F172A') '02_ Set-OptBadge(true) hardcoded #0F172A in Dark mode'

                Update-SchedulerStatus
                Assert-True ((Get-BrushHex $SyncHash.TxtSchedStatus.Foreground) -ne '#0F172A') '02_ Update-SchedulerStatus hardcoded #0F172A'

                Update-DefenderStatus | Out-Null
                Assert-True ((Get-BrushHex $TxtDefenderStatus.Foreground) -ne '#0F172A') '05_ Update-DefenderStatus hardcoded #0F172A'

                # Exercise 04_ Scan-InstalledAppsStatus with at least one uninstalled app
                if ($script:AppCheckboxes.Count -ge 1) {
                    $origPath = $script:AppCheckboxes[0].Tag.CheckPath
                    $script:AppCheckboxes[0].Tag.CheckPath = 'Z:\NonExistent_Probe_App.exe'
                    try {
                        Scan-InstalledAppsStatus -SilentIfBusy $true
                        $fgHex = Get-BrushHex $script:AppCheckboxes[0].Foreground
                        Assert-True ($fgHex -ne '#0F172A') '04_ Scan-InstalledAppsStatus hardcoded #0F172A for uninstalled app in Dark mode'
                        Assert-True ((Get-ColorLuminance $script:AppCheckboxes[0].Foreground.Color) -ge 400) '04_ uninstalled app foreground unreadable in Dark mode'
                    } finally {
                        $script:AppCheckboxes[0].Tag.CheckPath = $origPath
                    }
                }
            }
            Apply-AppTheme 'Light'
        }

        Invoke-TestCase -Id 'T2-F2-06' -TierNum 2 -Area 'F2' -Name 'App theme toggle does NOT mutate Windows OS theme registry' -Body {
            Ensure-Harness
            $persPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
            $before = Get-RegistrySubtreeSnapshot $persPath
            Apply-AppTheme 'Dark'
            Apply-AppTheme 'Light'
            $after = Get-RegistrySubtreeSnapshot $persPath
            Assert-Equal $after $before 'App theme toggle mutated Windows Personalize registry'
        }

        # --- F3 (6 tests) ---
        Invoke-TestCase -Id 'T2-F3-01' -TierNum 2 -Area 'F3' -Name 'Corrupt JSON profile import' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Import-UserProfile' -ErrorAction SilentlyContinue) 'Import-UserProfile undefined'
            Apply-AppTheme 'Dark' | Out-Null
            $ChkRestorePoint.IsChecked = $true
            $badFile = Join-Path $script:TestTempDir 'corrupt_profile.json'
            [System.IO.File]::WriteAllText($badFile, '{ corrupt : [ ', [System.Text.Encoding]::UTF8)

            $res = $false
            try { $res = Import-UserProfile $badFile } catch { $res = $false }
            Assert-Equal ([bool]$res) $false 'Corrupt JSON import should return false'
            Assert-Equal $script:CurrentAppTheme 'Dark' 'Corrupt import mutated AppTheme'
            Assert-Equal ([bool]$ChkRestorePoint.IsChecked) $true 'Corrupt import mutated checkbox state'
        }

        Invoke-TestCase -Id 'T2-F3-02' -TierNum 2 -Area 'F3' -Name 'Empty / 0-byte / missing profile file import' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Import-UserProfile' -ErrorAction SilentlyContinue) 'Import-UserProfile undefined'
            Apply-AppTheme 'Dark' | Out-Null
            $emptyFile = Join-Path $script:TestTempDir 'empty_profile.json'
            [System.IO.File]::WriteAllBytes($emptyFile, [byte[]]@())
            $missingFile = Join-Path $script:TestTempDir 'does_not_exist_profile.json'

            foreach ($f in @($emptyFile, $missingFile)) {
                $r = $false
                try { $r = Import-UserProfile $f } catch { $r = $false }
                Assert-Equal ([bool]$r) $false ("Expected false for invalid profile '{0}'" -f $f)
            }
            Assert-Equal $script:CurrentAppTheme 'Dark' 'Invalid file import altered AppTheme'
        }

        Invoke-TestCase -Id 'T2-F3-03' -TierNum 2 -Area 'F3' -Name 'Out-of-range ScaleIndex & DnsIndex clamping' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Import-UserProfile' -ErrorAction SilentlyContinue) 'Import-UserProfile undefined'
            $p1 = Join-Path $script:TestTempDir 'oob1.json'
            $p2 = Join-Path $script:TestTempDir 'oob2.json'
            (@{ ProfileVersion = '7.1'; AppTheme = 'Light'; ScaleIndex = -5; DnsIndex = 99 } | ConvertTo-Json) | Set-Content -Path $p1 -Encoding UTF8
            (@{ ProfileVersion = '7.1'; AppTheme = 'Light'; ScaleIndex = 999; DnsIndex = -1 } | ConvertTo-Json) | Set-Content -Path $p2 -Encoding UTF8

            $CmbScale.SelectedIndex = 2
            $CmbDnsProvider.SelectedIndex = 0
            Assert-True ([bool](Import-UserProfile $p1)) 'Import OOB1 failed'
            Assert-Equal $CmbScale.SelectedIndex 0 'ScaleIndex -5 did not clamp to 0'
            Assert-Equal $CmbDnsProvider.SelectedIndex ($CmbDnsProvider.Items.Count - 1) 'DnsIndex 99 did not clamp to max'

            $CmbScale.SelectedIndex = 2
            $CmbDnsProvider.SelectedIndex = 1
            Assert-True ([bool](Import-UserProfile $p2)) 'Import OOB2 failed'
            Assert-Equal $CmbScale.SelectedIndex ($CmbScale.Items.Count - 1) 'ScaleIndex 999 did not clamp to max'
            Assert-Equal $CmbDnsProvider.SelectedIndex 0 'DnsIndex -1 did not clamp to 0'
        }

        Invoke-TestCase -Id 'T2-F3-04' -TierNum 2 -Area 'F3' -Name 'Legacy v7.0 optimizer_config.json (no AppTheme, missing keys)' -Body {
            Ensure-Harness
            $legacyJson = @'
{
  "RestorePoint": true,
  "RefreshRate": true,
  "Scale": false,
  "ScaleIndex": 1,
  "PowerGame": true,
  "CheckedApps": ["Google.Chrome"]
}
'@
            $legacyPath = Join-Path $script:TestTempDir 'legacy_v70.json'
            [System.IO.File]::WriteAllText($legacyPath, $legacyJson, [System.Text.Encoding]::UTF8)

            $origCfg = $script:ConfigFilePath
            try {
                Apply-AppTheme 'Dark'
                $script:ConfigFilePath = $legacyPath
                Load-UserConfig -silent $true
                Assert-Equal $script:CurrentAppTheme 'Light' 'Missing AppTheme in legacy config did not default to Light'
                Assert-Equal $CmbScale.SelectedIndex 1 'Legacy ScaleIndex not loaded'
                Assert-True ([bool](Import-UserProfile $legacyPath)) 'Import-UserProfile failed on legacy v7.0 JSON'
                Assert-Equal $script:CurrentAppTheme 'Light' 'Import-UserProfile did not default AppTheme to Light'
            } finally {
                $script:ConfigFilePath = $origCfg
            }
        }

        Invoke-TestCase -Id 'T2-F3-05' -TierNum 2 -Area 'F3' -Name 'CheckedApps empty @() & unknown app IDs' -Body {
            Ensure-Harness
            foreach ($cb in $script:AppCheckboxes) { $cb.IsChecked = $true }
            $pEmpty = Join-Path $script:TestTempDir 'apps_empty.json'
            [System.IO.File]::WriteAllText($pEmpty, '{"ProfileVersion":"7.1","AppTheme":"Light","CheckedApps":[]}', [System.Text.Encoding]::UTF8)
            Assert-True ([bool](Import-UserProfile $pEmpty)) 'Empty CheckedApps import failed'
            $stillChecked = @($script:AppCheckboxes | Where-Object { $_.IsChecked -eq $true }).Count
            Assert-Equal $stillChecked 0 'Empty CheckedApps did not uncheck all apps'

            $pMixed = Join-Path $script:TestTempDir 'apps_mixed.json'
            [System.IO.File]::WriteAllText($pMixed, '{"ProfileVersion":"7.1","AppTheme":"Light","CheckedApps":["NonExistent.App.999","Google.Chrome"]}', [System.Text.Encoding]::UTF8)
            Assert-True ([bool](Import-UserProfile $pMixed)) 'Mixed CheckedApps import failed'
            $chromeCb = $script:AppCheckboxes | Where-Object { $_.Tag.Id -eq 'Google.Chrome' } | Select-Object -First 1
            Assert-NotNull $chromeCb 'Google.Chrome checkbox not found'
            Assert-Equal ([bool]$chromeCb.IsChecked) $true 'Google.Chrome was not checked'
        }

        Invoke-TestCase -Id 'T2-F3-06' -TierNum 2 -Area 'F3' -Name 'Export to unwritable / invalid path error handling' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Export-UserProfile' -ErrorAction SilentlyContinue) 'Export-UserProfile undefined'
            $res = $true
            try {
                $res = Export-UserProfile 'Z:\NonExistentDir_999\profile.json'
            } catch {
                $res = $false
            }
            Assert-Equal ([bool]$res) $false 'Export to invalid path should fail gracefully with false/caught error'
        }

        # --- F4 (6 tests) ---
        Invoke-TestCase -Id 'T2-F4-01' -TierNum 2 -Area 'F4' -Name 'Empty / null service list to Invoke-ServiceLightweightApply' -Body {
            Ensure-Harness
            $r = Invoke-ServiceLightweightApply -Services @() -DryRun
            Assert-NotNull $r 'Empty service apply returned null'
            Assert-Equal ([int]$r.Applied) 0 'Empty service apply reported non-zero Applied'
        }

        Invoke-TestCase -Id 'T2-F4-02' -TierNum 2 -Area 'F4' -Name 'Missing / non-existent OS service in dry-run' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'SysMain' = [PSCustomObject]@{ Name = 'SysMain'; StartType = 'Automatic'; Status = 'Running' }
            }
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore @{} -Action {
                $list = @(
                    [PSCustomObject]@{ Name = 'NonExistentSvc_Win11Opt_Test'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'SysMain'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' }
                )
                $r = Invoke-ServiceLightweightApply -Services $list -DryRun -BackupRegistryPath 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup'
                Assert-True ($r.Skipped -ge 1) 'Missing service was not counted as Skipped'
                Assert-True ($r.Applied -ge 1) 'Batch aborted instead of continuing to valid service SysMain'
            }
        }

        Invoke-TestCase -Id 'T2-F4-03' -TierNum 2 -Area 'F4' -Name 'Protected/critical service guard' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'RpcSs'     = [PSCustomObject]@{ Name = 'RpcSs'; StartType = 'Automatic' }
                'WinDefend' = [PSCustomObject]@{ Name = 'WinDefend'; StartType = 'Automatic' }
                'lsass'     = [PSCustomObject]@{ Name = 'lsass'; StartType = 'Automatic' }
                'EventLog'  = [PSCustomObject]@{ Name = 'EventLog'; StartType = 'Automatic' }
            }
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore @{} -Action {
                $badTargets = @(
                    [PSCustomObject]@{ Name = 'RpcSs'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'WinDefend'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'lsass'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'EventLog'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' }
                )
                $r = Invoke-ServiceLightweightApply -Services $badTargets -BackupRegistryPath 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup'
                Assert-Equal ([int]$r.Applied) 0 'Protected critical services were not blocked'
                Assert-Equal $mockSvcs['RpcSs'].StartType 'Automatic' 'RpcSs was modified'
                Assert-Equal $mockSvcs['WinDefend'].StartType 'Automatic' 'WinDefend was modified'
            }
        }

        Invoke-TestCase -Id 'T2-F4-04' -TierNum 2 -Area 'F4' -Name 'Invalid StartType rejection' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'SysMain' = [PSCustomObject]@{ Name = 'SysMain'; StartType = 'Automatic' }
            }
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore @{} -Action {
                $bad = @([PSCustomObject]@{ Name = 'SysMain'; TargetStartType = 'BogusMode'; RecommendedStartType = 'BogusMode' })
                $r = Invoke-ServiceLightweightApply -Services $bad -BackupRegistryPath 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup'
                Assert-Equal ([int]$r.Applied) 0 'Invalid StartType BogusMode was applied'
                Assert-Equal $script:MockServiceCalls.Count 0 'Set-Service was invoked with invalid StartType'
            }
        }

        Invoke-TestCase -Id 'T2-F4-05' -TierNum 2 -Area 'F4' -Name 'Missing ServiceBackup fallback in Tab 3 RevServiceOpt' -Body {
            Ensure-Harness
            $cat = @(Get-ManagedServiceCatalog)
            $mockSvcs = @{}
            foreach ($c in $cat) {
                $mockSvcs[$c.Name] = [PSCustomObject]@{ Name = $c.Name; StartType = 'Disabled' }
            }
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore @{} -Action {
                foreach ($cb in $revCheckboxes) { $cb.IsChecked = $false }
                ($script:window.FindName('RevServiceOpt')).IsChecked = $true
                Invoke-ButtonClick $SyncHash.BtnRestore
                Assert-True ($script:MockServiceCalls.Count -ge 1) 'RevServiceOpt did not restore any services when ServiceBackup missing'
                foreach ($call in $script:MockServiceCalls) {
                    Assert-True (@('Automatic', 'Manual') -contains $call.StartupType) ("Unexpected fallback StartType: {0}" -f $call.StartupType)
                }
            }
        }

        Invoke-TestCase -Id 'T2-F4-06' -TierNum 2 -Area 'F4' -Name 'CancelRequested mid-batch stops remaining services' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'SysMain'    = [PSCustomObject]@{ Name = 'SysMain'; StartType = 'Automatic' }
                'MapsBroker' = [PSCustomObject]@{ Name = 'MapsBroker'; StartType = 'Manual' }
                'DiagTrack'  = [PSCustomObject]@{ Name = 'DiagTrack'; StartType = 'Automatic' }
                'WSearch'    = [PSCustomObject]@{ Name = 'WSearch'; StartType = 'Automatic' }
            }
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore @{} -Action {
                $list = @(
                    [PSCustomObject]@{ Name = 'SysMain'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'MapsBroker'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'DiagTrack'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'WSearch'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' }
                )
                $cmd = Get-Command 'Invoke-ServiceLightweightApply'
                $SyncHash.CancelRequested = $false
                if ($cmd.Parameters.ContainsKey('ServiceAction')) {
                    $cb = { param($n, $t) Set-Service -Name $n -StartupType $t; $SyncHash.CancelRequested = $true }
                    $null = Invoke-ServiceLightweightApply -Services $list -BackupRegistryPath 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup' -ServiceAction $cb
                } else {
                    # Wrap Set-Service locally to cancel after 1st item
                    function Set-Service { param([string]$Name, [string]$StartupType, $ErrorAction)
                        [void]$script:MockServiceCalls.Add([PSCustomObject]@{ Name = $Name; StartupType = $StartupType })
                        $script:MockServices[$Name].StartType = $StartupType
                        $SyncHash.CancelRequested = $true
                    }
                    $null = Invoke-ServiceLightweightApply -Services $list -BackupRegistryPath 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup'
                }
                $SyncHash.CancelRequested = $false
                Assert-Equal $script:MockServiceCalls.Count 1 ("Expected only 1 service before cancel, got {0}" -f $script:MockServiceCalls.Count)
            }
        }

        # --- F5 (6 tests) ---
        Invoke-TestCase -Id 'T2-F5-01' -TierNum 2 -Area 'F5' -Name 'Invalid single port numbers rejected' -Body {
            Ensure-Harness
            foreach ($p in @('0', '65536', '-1', '99999')) {
                Assert-Equal ([bool](Test-ValidPortSpec $p)) $false ("Expected invalid port '{0}' to return False" -f $p)
            }
        }

        Invoke-TestCase -Id 'T2-F5-02' -TierNum 2 -Area 'F5' -Name 'Boundary valid port specs accepted' -Body {
            Ensure-Harness
            foreach ($p in @('1', '65535', '80-443', '1-65535')) {
                Assert-Equal ([bool](Test-ValidPortSpec $p)) $true ("Expected valid boundary port '{0}' to return True" -f $p)
            }
        }

        Invoke-TestCase -Id 'T2-F5-03' -TierNum 2 -Area 'F5' -Name 'Reversed / malformed port ranges & strings rejected' -Body {
            Ensure-Harness
            foreach ($p in @('100-50', 'abc', '', '   ', $null, '-80', '80-', '80-65536', '80-80-90')) {
                Assert-Equal ([bool](Test-ValidPortSpec $p)) $false ("Expected malformed port '{0}' to return False" -f $p)
            }
        }

        Invoke-TestCase -Id 'T2-F5-04' -TierNum 2 -Area 'F5' -Name 'Invoke-FirewallRuleOperation rejects invalid Action or Port' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Invoke-FirewallRuleOperation' -ErrorAction SilentlyContinue) 'Invoke-FirewallRuleOperation undefined'
            $mockFw = @{}
            Invoke-InShimmedScope -FirewallStore $mockFw -Action {
                $r1 = $null; $threw1 = $false
                try { $r1 = Invoke-FirewallRuleOperation -Action 'DropTable' -Name 'Win11Opt_Bad1' -Port '80' } catch { $threw1 = $true }
                Assert-True ($threw1 -or ($r1 -eq $false) -or ($null -ne $r1 -and $r1.Success -eq $false)) 'Invalid -Action DropTable was accepted'

                $r2 = $null; $threw2 = $false
                try { $r2 = Invoke-FirewallRuleOperation -Action 'Add' -Name 'Win11Opt_Bad2' -Port '99999' -Direction 'Inbound' -Protocol 'TCP' -RuleAction 'Block' } catch { $threw2 = $true }
                Assert-True ($threw2 -or ($r2 -eq $false) -or ($null -ne $r2 -and $r2.Success -eq $false)) 'Invalid -Port 99999 was accepted'
                Assert-Equal $script:MockFirewallCalls.Count 0 'Invalid operation still called firewall cmdlet'
            }
        }

        Invoke-TestCase -Id 'T2-F5-05' -TierNum 2 -Area 'F5' -Name 'Win11Opt_* non-interference with unrelated firewall rules' -Body {
            Ensure-Harness
            $mockFw = @{
                'Win11Opt_BlockSMB' = [PSCustomObject]@{ Name = 'Win11Opt_BlockSMB'; Group = 'Win11_Optimizer_Pro'; Enabled = 'True' }
                'CoreNet-DNS'       = [PSCustomObject]@{ Name = 'CoreNet-DNS'; Group = 'Core Networking'; Enabled = 'True' }
                'MyCustomApp'       = [PSCustomObject]@{ Name = 'MyCustomApp'; Group = ''; Enabled = 'True' }
            }
            Invoke-InShimmedScope -FirewallStore $mockFw -Action {
                foreach ($cb in $revCheckboxes) { $cb.IsChecked = $false }
                ($script:window.FindName('RevFirewallRules')).IsChecked = $true
                Invoke-ButtonClick $SyncHash.BtnRestore
                Assert-True (-not $mockFw.ContainsKey('Win11Opt_BlockSMB')) 'Win11Opt_BlockSMB not removed'
                Assert-True ($mockFw.ContainsKey('CoreNet-DNS')) 'Unrelated rule CoreNet-DNS was deleted!'
                Assert-True ($mockFw.ContainsKey('MyCustomApp')) 'Unrelated rule MyCustomApp was deleted!'
            }
        }

        Invoke-TestCase -Id 'T2-F5-06' -TierNum 2 -Area 'F5' -Name 'CancelRequested mid-batch stops remaining firewall rules' -Body {
            Ensure-Harness
            $mockFw = @{
                'Win11Opt_R1' = [PSCustomObject]@{ Name = 'Win11Opt_R1'; Group = 'Win11_Optimizer_Pro'; Enabled = 'True' }
                'Win11Opt_R2' = [PSCustomObject]@{ Name = 'Win11Opt_R2'; Group = 'Win11_Optimizer_Pro'; Enabled = 'True' }
                'Win11Opt_R3' = [PSCustomObject]@{ Name = 'Win11Opt_R3'; Group = 'Win11_Optimizer_Pro'; Enabled = 'True' }
                'Win11Opt_R4' = [PSCustomObject]@{ Name = 'Win11Opt_R4'; Group = 'Win11_Optimizer_Pro'; Enabled = 'True' }
            }
            Invoke-InShimmedScope -FirewallStore $mockFw -Action {
                $script:MockCancelAfterFwRemoveCount = 1
                foreach ($cb in $revCheckboxes) { $cb.IsChecked = $false }
                ($script:window.FindName('RevFirewallRules')).IsChecked = $true
                Invoke-ButtonClick $SyncHash.BtnRestore
                $SyncHash.CancelRequested = $false
                Assert-Equal $script:MockFwRemoveCounter 1 ("Expected 1 firewall rule removed before cancel, got {0}" -f $script:MockFwRemoveCounter)
                Assert-Equal $mockFw.Count 3 'Remaining 3 rules should stay intact after cancellation'
            }
        }

        # --- F6 (6 tests) ---
        Invoke-TestCase -Id 'T2-F6-01' -TierNum 2 -Area 'F6' -Name 'PS 5.1 empty & single-element array ConvertTo-Json safety' -Body {
            Ensure-Harness
            # Case A: 0 checked apps
            foreach ($cb in $script:AppCheckboxes) { $cb.IsChecked = $false }
            $prof0 = Join-Path $script:TestTempDir 'arr0.json'
            Save-UserConfig
            Export-UserProfile $prof0 | Out-Null
            $cfg0 = Get-Content -Path $script:ConfigFilePath -Raw -Encoding UTF8 | ConvertFrom-Json
            $p0   = Get-Content -Path $prof0 -Raw -Encoding UTF8 | ConvertFrom-Json
            Assert-True ($cfg0.CheckedApps -is [System.Array]) 'Save-UserConfig empty CheckedApps is not JSON array'
            Assert-Equal $cfg0.CheckedApps.Count 0 'Empty CheckedApps count != 0'
            Assert-True ($p0.CheckedApps -is [System.Array]) 'Export-UserProfile empty CheckedApps is not JSON array'
            Assert-Equal $p0.CheckedApps.Count 0 'Export empty CheckedApps count != 0'

            # Case B: 1 checked app
            if ($script:AppCheckboxes.Count -ge 1) { $script:AppCheckboxes[0].IsChecked = $true }
            $prof1 = Join-Path $script:TestTempDir 'arr1.json'
            Save-UserConfig
            Export-UserProfile $prof1 | Out-Null
            $cfg1 = Get-Content -Path $script:ConfigFilePath -Raw -Encoding UTF8 | ConvertFrom-Json
            $p1   = Get-Content -Path $prof1 -Raw -Encoding UTF8 | ConvertFrom-Json
            Assert-True ($cfg1.CheckedApps -is [System.Array]) 'Save-UserConfig 1-item CheckedApps collapsed to scalar'
            Assert-Equal $cfg1.CheckedApps.Count 1 '1-item CheckedApps count != 1'
            Assert-True ($p1.CheckedApps -is [System.Array]) 'Export-UserProfile 1-item CheckedApps collapsed to scalar'
            Assert-Equal $p1.CheckedApps.Count 1 'Export 1-item CheckedApps count != 1'
        }

        Invoke-TestCase -Id 'T2-F6-02' -TierNum 2 -Area 'F6' -Name 'LargeFileFinder ReparsePoint junction loop safety' -Body {
            Ensure-Harness
            $scanDir = Join-Path $script:TestTempDir 'lf_scan_root'
            $outsideDir = Join-Path $script:TestTempDir 'lf_outside_target'
            New-Item -Path $scanDir -ItemType Directory -Force | Out-Null
            New-Item -Path $outsideDir -ItemType Directory -Force | Out-Null
            $bigFile = Join-Path $outsideDir 'big_sparse_510mb.bin'
            $fs = [System.IO.File]::Create($bigFile)
            try { $fs.SetLength(510MB) } finally { $fs.Close() }

            $lnk = Join-Path $scanDir 'junction_to_outside'
            $junctionCreated = $false
            try {
                New-Item -ItemType Junction -Path $lnk -Target $outsideDir -ErrorAction Stop | Out-Null
                $junctionCreated = $true
            } catch {
                $junctionCreated = $false
            }

            $tab5Path = Join-Path $WorkspaceRoot 'src\07_Tab5_BackupUtils.ps1'
            $txt = [System.IO.File]::ReadAllText($tab5Path, [System.Text.Encoding]::UTF8)
            Assert-True ($txt -match 'ReparsePoint') '07_Tab5_BackupUtils.ps1 lacks ReparsePoint exclusion'

            if ($junctionCreated) {
                try {
                    $astInfo = Test-Ps51Ast $tab5Path
                    $lfAddClick = $astInfo.Ast.Find({
                        param($n)
                        $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                        $n.Extent.Text -match 'BtnLargeFileFinder\.Add_Click'
                    }, $true)
                    $bgCall = $lfAddClick.Find({
                        param($n)
                        $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Start-BackgroundTask'
                    }, $true)
                    $sbAst = $bgCall.Find({ param($n) $n -is [System.Management.Automation.Language.ScriptBlockExpressionAst] }, $true)
                    $scanSb = [scriptblock]::Create($sbAst.ScriptBlock.Extent.Text.TrimStart('{').TrimEnd('}'))

                    Invoke-InShimmedScope -Action {
                        $Params = @{ RootPath = $scanDir }
                        $safeScan = Get-NeutralizedScriptBlock $scanSb
                        $SyncHash.TxtUtilStatus.Text = ''
                        & $safeScan
                        Assert-Contains $SyncHash.TxtUtilStatus.Text '0개' 'LargeFileFinder traversed into ReparsePoint junction!'
                    }
                } finally {
                    try { [System.IO.Directory]::Delete($lnk) } catch {}
                }
            } else {
                # Sandboxed host blocks mklink/junction creation: verify no unguarded -Recurse traversal and verify ReparsePoint guard AST
                $mLf = [regex]::Match($txt, '(?s)BtnLargeFileFinder\.Add_Click\(\{.*?\r?\n\}\)')
                Assert-True $mLf.Success 'BtnLargeFileFinder block not found'
                Assert-True ($mLf.Value -notmatch 'Get-ChildItem[^\r\n]*-Recurse') 'LargeFileFinder uses unguarded Get-ChildItem -Recurse that traverses ReparsePoints'
                Assert-True ($mLf.Value -match '\[IO\.FileAttributes\]::ReparsePoint|FileAttributes\]::ReparsePoint') 'LargeFileFinder does not check FileAttributes::ReparsePoint'
            }
        }

        Invoke-TestCase -Id 'T2-F6-03' -TierNum 2 -Area 'F6' -Name 'Set-ItemProperty missing registry key path guard (03_ & 05_)' -Body {
            $unguarded = @()
            foreach ($rel in @('src\03_Tab1_SystemOpt.ps1', 'src\05_Tab3_SecurityRestore.ps1')) {
                $full = Join-Path $WorkspaceRoot $rel
                $astInfo = Test-Ps51Ast $full
                $setCmds = @($astInfo.Ast.FindAll({
                    param($n)
                    $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-ItemProperty'
                }, $true))
                foreach ($sc in $setCmds) {
                    $pathArg = $null
                    for ($i = 1; $i -lt $sc.CommandElements.Count; $i++) {
                        $el = $sc.CommandElements[$i]
                        if ($el -is [System.Management.Automation.Language.CommandParameterAst] -and $el.ParameterName -eq 'Path') {
                            if ($null -ne $el.Argument) { $pathArg = $el.Argument.Extent.Text }
                            elseif ($i + 1 -lt $sc.CommandElements.Count) { $pathArg = $sc.CommandElements[$i + 1].Extent.Text }
                            break
                        }
                    }
                    if ([string]::IsNullOrWhiteSpace($pathArg)) { continue }
                    $hasNewOrTest = Test-SetItemPropertyGuarded -SetCmd $sc -PathArg $pathArg
                    if (-not $hasNewOrTest) { $unguarded += ("{0}:L{1}" -f $rel, $sc.Extent.StartLineNumber) }
                }
            }
            Assert-True ($unguarded.Count -eq 0) ("Missing key path could throw ItemNotFoundException at: {0}" -f ($unguarded -join ', '))
        }

        Invoke-TestCase -Id 'T2-F6-04' -TierNum 2 -Area 'F6' -Name 'Dispatcher shutdown & null guard on Write-UiLog, Set-UiProgress, Refresh-LogView, Bg-*' -Body {
            Ensure-Harness
            # Extract $helperInit from Start-BackgroundTask AST to test real Bg-Log / Bg-Progress / Bg-RestoreButtons
            $coreAst = (Test-Ps51Ast (Join-Path $WorkspaceRoot 'src\02_Core_Engine.ps1')).Ast
            $startFn = $coreAst.Find({
                param($n)
                $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Start-BackgroundTask'
            }, $true)
            $helperAssign = $startFn.Find({
                param($n)
                $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$helperInit'
            }, $true)
            Assert-NotNull $helperAssign 'Could not extract $helperInit from Start-BackgroundTask'
            $helperSb = [scriptblock]::Create($helperAssign.Right.Expression.ScriptBlock.Extent.Text.TrimStart('{').TrimEnd('}'))

            $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
            $ps = [powershell]::Create(); $ps.Runspace = $rs
            [void]$ps.AddScript({
                Add-Type -AssemblyName PresentationFramework, WindowsBase
                $w = New-Object System.Windows.Window
                $w.Dispatcher.InvokeShutdown()
                return $w
            })
            $shutWin = $ps.Invoke()[0]
            $origWin = $SyncHash.Window
            try {
                foreach ($testWin in @($shutWin, $null)) {
                    $SyncHash.Window = $testWin
                    Write-UiLog 'T2F604_UiLog'
                    Set-UiProgress 77 'T2F604_Progress'
                    Refresh-LogView
                    & {
                        . $helperSb
                        $SyncHash.IsRunning = $true
                        Bg-Log 'T2F604_BgLog'
                        Bg-Progress 88 'T2F604_BgProgress'
                        Bg-RestoreButtons
                        Assert-Equal $SyncHash.IsRunning $false 'Bg-RestoreButtons failed to reset IsRunning'
                    }
                }
            } finally {
                $SyncHash.Window = $origWin
                $SyncHash.IsRunning = $false
                try { $ps.Dispose() } catch {}
                try { $rs.Close(); $rs.Dispose() } catch {}
            }
        }

        Invoke-TestCase -Id 'T2-F6-05' -TierNum 2 -Area 'F6' -Name 'Start-BackgroundTask concurrent re-entrancy guard' -Body {
            Ensure-Harness
            # Run inside isolated child PowerShell runspace or inspect/test re-entrancy with mocked MessageBox via AST check + live guard
            # Check live guard in a background runspace? No, Start-BackgroundTask uses [MessageBox]::Show when IsRunning=$true.
            # Test non-blocking re-entrancy by running Start-BackgroundTask in a child scope with AST-neutralized Start-BackgroundTask?
            # Wait: verify the REAL Start-BackgroundTask AST refuses when $SyncHash.IsRunning is $true AND verify live re-entrancy by overriding MessageBox via a compiled proxy? No, test real Start-BackgroundTask in an isolated STA child runspace with dummy non-blocking flow or verify AST + live state!
            $coreAst = (Test-Ps51Ast (Join-Path $WorkspaceRoot 'src\02_Core_Engine.ps1')).Ast
            $startFn = $coreAst.Find({
                param($n)
                $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Start-BackgroundTask'
            }, $true)
            Assert-NotNull $startFn 'Start-BackgroundTask missing'
            $fnText = $startFn.Extent.Text
            Assert-True ($fnText -match 'if\s*\(\s*\$SyncHash\.IsRunning\s*\)\s*\{[\s\S]*?return\s*\}') 'Start-BackgroundTask missing IsRunning re-entrancy guard'

            # Verify live CancelRequested preservation when neutralized Start-BackgroundTask runs while IsRunning=$true
            $neutralSb = Get-NeutralizedScriptBlock ((Get-Item Function:\Start-BackgroundTask).ScriptBlock)
            $origStart = (Get-Item Function:\Start-BackgroundTask).ScriptBlock
            try {
                Set-Item Function:\script:Start-BackgroundTask -Value $neutralSb
                $SyncHash.IsRunning = $true
                $SyncHash.CancelRequested = $true
                $script:ReEntrantRan = $false
                Start-BackgroundTask -ScriptBlock { $script:ReEntrantRan = $true }
                Assert-Equal $script:ReEntrantRan $false 'Re-entrant background task executed while IsRunning=True'
                Assert-Equal $SyncHash.CancelRequested $true 'Re-entrant guard cleared active CancelRequested flag'
            } finally {
                Set-Item Function:\script:Start-BackgroundTask -Value $origStart
                $SyncHash.IsRunning = $false
                $SyncHash.CancelRequested = $false
            }
        }

        Invoke-TestCase -Id 'T2-F6-06' -TierNum 2 -Area 'F6' -Name 'winget missing command resilience' -Body {
            Ensure-Harness
            # Test that winget-dependent paths in 04_ and 07_ check Get-Command "winget" before invoking
            foreach ($btnName in @('BtnSetupAmd60fps', 'BtnScanWingetUpgrades', 'BtnExportWingetApps', 'BtnImportWingetApps', 'BtnExportAppsSnapshot')) {
                $btn = $SyncHash.$btnName
                Assert-NotNull $btn ("Missing button {0}" -f $btnName)
            }
            # Inspect AST of Click handlers and Bg-InstallPkg for Get-Command "winget" guards
            foreach ($rel in @('src\02_Core_Engine.ps1', 'src\04_Tab2_DriversApps.ps1', 'src\06_Tab4_Maintenance.ps1', 'src\07_Tab5_BackupUtils.ps1')) {
                $astInfo = Test-Ps51Ast (Join-Path $WorkspaceRoot $rel)
                $wgRuns = @($astInfo.Ast.FindAll({
                    param($n)
                    $n -is [System.Management.Automation.Language.CommandAst] -and
                    $n.Extent.Text -match '[''"]winget[''"]' -and
                    $n.GetCommandName() -in @('Start-Process', 'Bg-RunExternalCapture')
                }, $true))
                foreach ($wr in $wgRuns) {
                    $guarded = $false
                    $cur = $wr.Parent
                    while ($null -ne $cur) {
                        if ($cur -is [System.Management.Automation.Language.StatementBlockAst]) {
                            foreach ($st in $cur.Statements) {
                                if ($st.Extent.EndOffset -ge $wr.Extent.StartOffset) { break }
                                $gcPrev = @($st.FindAll({
                                    param($gc)
                                    $gc -is [System.Management.Automation.Language.CommandAst] -and
                                    $gc.GetCommandName() -eq 'Get-Command' -and
                                    $gc.Extent.Text -match '[''"]winget[''"]'
                                }, $true))
                                if ($gcPrev.Count -gt 0) { $guarded = $true; break }
                            }
                        } elseif ($cur -is [System.Management.Automation.Language.IfStatementAst]) {
                            foreach ($cl in $cur.Clauses) {
                                $bodyExt = $cl.Item2.Extent
                                if ($bodyExt.StartOffset -le $wr.Extent.StartOffset -and $wr.Extent.EndOffset -le $bodyExt.EndOffset) {
                                    $gcCond = @($cl.Item1.FindAll({
                                        param($gc)
                                        $gc -is [System.Management.Automation.Language.CommandAst] -and
                                        $gc.GetCommandName() -eq 'Get-Command' -and
                                        $gc.Extent.Text -match '[''"]winget[''"]'
                                    }, $true))
                                    if ($gcCond.Count -gt 0) { $guarded = $true; break }
                                }
                            }
                        }
                        if ($guarded) { break }
                        if ($cur -is [System.Management.Automation.Language.FunctionDefinitionAst]) { break }
                        if ($cur -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and
                            $cur.Parent -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                            $cur.Parent.Member.Extent.Text -like 'Add_*') { break }
                        $cur = $cur.Parent
                    }
                    Assert-True $guarded ("Unguarded winget invocation in {0}:L{1}" -f $rel, $wr.Extent.StartLineNumber)
                }
            }
        }
    }

    # ==========================================================================
    # TIER 3 — Cross-Feature Pairwise Combinations (7 Tests)
    # ==========================================================================
    if ($Tier -eq '3' -or $Tier -eq 'All') {
        Write-Host "`n=== TIER 3: Cross-Feature Pairwise Combinations ===" -ForegroundColor Cyan

        Invoke-TestCase -Id 'T3-01' -TierNum 3 -Area 'F2+F1+F6' -Name 'Theme Toggle + All 5 Sub-Window Inheritances + Badge Contrast' -Body {
            Ensure-Harness
            $subVars = @('dlgXaml', 'procXaml', 'lfXaml', 'svcXaml', 'fwXaml')
            $entries = Get-InlineXamlEntries
            foreach ($theme in @('Dark', 'Light')) {
                Apply-AppTheme $theme
                $pal = Get-ThemePalette $theme
                foreach ($sv in $subVars) {
                    $ent = $entries | Where-Object { $_.VarName -eq $sv } | Select-Object -First 1
                    Assert-NotNull $ent ("Missing sub-window XAML: {0}" -f $sv)
                    [xml]$doc = $ent.XmlText
                    $sw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
                    try {
                        Apply-WindowTheme $sw $theme
                        Assert-Equal (Get-BrushHex $sw.Background) $pal['BrushWindowBg'].ToUpper() ("{0} Background mismatch in {1}" -f $sv, $theme)
                        foreach ($k in $script:ExpectedBrushKeys) {
                            Assert-True ($sw.Resources.Contains($k)) ("{0} missing {1} in {2}" -f $sv, $k, $theme)
                        }
                    } finally {
                        $sw.Close()
                    }
                }
            }

            Invoke-InShimmedScope -Action {
                function Get-ScheduledTask { param($TaskName, $ErrorAction) return $null }
                function Get-MpComputerStatus { param($ErrorAction) return [PSCustomObject]@{ RealTimeProtectionEnabled = $true } }
                function Get-Command { param([string]$Name, $ErrorAction) if ($Name -eq 'winget') { return $null }; return Microsoft.PowerShell.Core\Get-Command @PSBoundParameters }

                Apply-AppTheme 'Dark'
                Set-OptBadge $ChkExplorer $false
                Update-DefenderStatus | Out-Null
                Update-SchedulerStatus
                Assert-True ((Get-BrushHex $ChkExplorer.Foreground) -ne '#0F172A') 'Set-OptBadge left #0F172A in Dark mode'
                Assert-True ((Get-ColorLuminance $ChkExplorer.Foreground.Color) -ge 400) 'Badge unreadable in Dark mode'
                if ($script:AppCheckboxes.Count -ge 1) {
                    $orig = $script:AppCheckboxes[0].Tag.CheckPath
                    $script:AppCheckboxes[0].Tag.CheckPath = 'Z:\Missing_T301.exe'
                    try {
                        Scan-InstalledAppsStatus -SilentIfBusy $true
                        Assert-True ((Get-BrushHex $script:AppCheckboxes[0].Foreground) -ne '#0F172A') '04_ Scan-InstalledAppsStatus left #0F172A in Dark mode'
                    } finally {
                        $script:AppCheckboxes[0].Tag.CheckPath = $orig
                    }
                }
            }
            Apply-AppTheme 'Light'
        }

        Invoke-TestCase -Id 'T3-02' -TierNum 3 -Area 'F3+F2+F1' -Name 'Profile Export -> UI/Theme Mutation -> Profile Import Full Restoration' -Body {
            Ensure-Harness
            Apply-AppTheme 'Dark'
            $CmbScale.SelectedIndex = 3
            $CmbDnsProvider.SelectedIndex = 1
            $ChkRestorePoint.IsChecked = $true
            $ChkFastDns.IsChecked = $true
            $ChkWsl2.IsChecked = $true
            $ChkUltimatePower.IsChecked = $true
            for ($i = 0; $i -lt $script:AppCheckboxes.Count; $i++) {
                $script:AppCheckboxes[$i].IsChecked = ($i -lt 3)
            }
            $tmp = Join-Path $script:TestTempDir 't3_02.json'
            Assert-True ([bool](Export-UserProfile $tmp)) 'Export failed'

            # Opposite mutation
            Apply-AppTheme 'Light'
            $CmbScale.SelectedIndex = 0
            $CmbDnsProvider.SelectedIndex = 0
            $ChkRestorePoint.IsChecked = $false
            $ChkFastDns.IsChecked = $false
            $ChkWsl2.IsChecked = $false
            $ChkUltimatePower.IsChecked = $false
            foreach ($cb in $script:AppCheckboxes) { $cb.IsChecked = $false }

            Assert-True ([bool](Import-UserProfile $tmp)) 'Import failed'
            Assert-Equal $script:CurrentAppTheme 'Dark' 'Theme not restored'
            Assert-Equal (Get-BrushHex $script:window.Resources['BrushWindowBg']) (Get-ThemePalette 'Dark')['BrushWindowBg'].ToUpper() 'Window resources not restored'
            Assert-Equal $CmbScale.SelectedIndex 3 'ScaleIndex not restored'
            Assert-Equal $CmbDnsProvider.SelectedIndex 1 'DnsIndex not restored'
            Assert-Equal ([bool]$ChkRestorePoint.IsChecked) $true 'RestorePoint not restored'
            Assert-Equal ([bool]$ChkWsl2.IsChecked) $true 'Wsl2 not restored'
            Assert-Equal ([bool]$ChkUltimatePower.IsChecked) $true 'UltimatePower not restored'
            for ($i = 0; $i -lt [Math]::Min(3, $script:AppCheckboxes.Count); $i++) {
                Assert-Equal ([bool]$script:AppCheckboxes[$i].IsChecked) $true ("App index {0} not restored" -f $i)
            }
        }

        Invoke-TestCase -Id 'T3-03' -TierNum 3 -Area 'F4+F6' -Name 'Service Lightweight Manager Mock -> Tab 3 RevServiceOpt Restore' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'SysMain'    = [PSCustomObject]@{ Name = 'SysMain'; StartType = 'Automatic' }
                'MapsBroker' = [PSCustomObject]@{ Name = 'MapsBroker'; StartType = 'Manual' }
                'DiagTrack'  = [PSCustomObject]@{ Name = 'DiagTrack'; StartType = 'Automatic' }
            }
            $mockReg = @{}
            Invoke-InShimmedScope -ServiceStore $mockSvcs -RegStore $mockReg -Action {
                $targets = @(
                    [PSCustomObject]@{ Name = 'SysMain'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'MapsBroker'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'DiagTrack'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' }
                )
                $bakPath = 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup'
                $null = Invoke-ServiceLightweightApply -Services $targets -BackupRegistryPath $bakPath
                Assert-Equal $mockSvcs['SysMain'].StartType 'Disabled' 'SysMain not disabled'
                Assert-Equal $mockSvcs['MapsBroker'].StartType 'Disabled' 'MapsBroker not disabled'
                Assert-Equal $mockReg[$bakPath]['SysMain'] 'Automatic' 'Backup SysMain missing'
                Assert-Equal $mockReg[$bakPath]['MapsBroker'] 'Manual' 'Backup MapsBroker missing'

                foreach ($cb in $revCheckboxes) { $cb.IsChecked = $false }
                ($script:window.FindName('RevServiceOpt')).IsChecked = $true
                Invoke-ButtonClick $SyncHash.BtnRestore
                Assert-Equal $mockSvcs['SysMain'].StartType 'Automatic' 'Tab 3 restore failed on SysMain'
                Assert-Equal $mockSvcs['MapsBroker'].StartType 'Manual' 'Tab 3 restore failed on MapsBroker'
                Assert-Equal $mockSvcs['DiagTrack'].StartType 'Automatic' 'Tab 3 restore failed on DiagTrack'
            }
        }

        Invoke-TestCase -Id 'T3-04' -TierNum 3 -Area 'F5+F6' -Name 'Firewall Manager Mock Add/Disable -> Tab 3 RevFirewallRules Selective Cleanup' -Body {
            Ensure-Harness
            $mockFw = @{
                'CoreNet-HTTP'    = [PSCustomObject]@{ Name = 'CoreNet-HTTP'; Group = 'Core Networking'; Enabled = 'True' }
                'CustomApp-Allow' = [PSCustomObject]@{ Name = 'CustomApp-Allow'; Group = ''; Enabled = 'True' }
            }
            Invoke-InShimmedScope -FirewallStore $mockFw -Action {
                $null = Invoke-FirewallRuleOperation -Action 'Add' -Name 'Win11Opt_Block445' -Direction 'Inbound' -Protocol 'TCP' -Port '445' -RuleAction 'Block'
                $null = Invoke-FirewallRuleOperation -Action 'Add' -Name 'Win11Opt_Block3389' -Direction 'Inbound' -Protocol 'TCP' -Port '3389' -RuleAction 'Block'
                $null = Invoke-FirewallRuleOperation -Action 'Disable' -Name 'Win11Opt_Block3389'
                Assert-True ($mockFw.ContainsKey('Win11Opt_Block445')) 'Win11Opt_Block445 not created'
                Assert-Equal $mockFw['Win11Opt_Block445'].Group 'Win11_Optimizer_Pro' 'Group mismatch'
                Assert-Equal $mockFw['Win11Opt_Block3389'].Enabled 'False' 'Disable action failed'

                foreach ($cb in $revCheckboxes) { $cb.IsChecked = $false }
                ($script:window.FindName('RevFirewallRules')).IsChecked = $true
                Invoke-ButtonClick $SyncHash.BtnRestore
                Assert-True (-not $mockFw.ContainsKey('Win11Opt_Block445')) 'Win11Opt_Block445 not removed'
                Assert-True (-not $mockFw.ContainsKey('Win11Opt_Block3389')) 'Win11Opt_Block3389 not removed'
                Assert-True ($mockFw.ContainsKey('CoreNet-HTTP')) 'Unrelated CoreNet-HTTP removed!'
                Assert-True ($mockFw.ContainsKey('CustomApp-Allow')) 'Unrelated CustomApp-Allow removed!'
            }
        }

        Invoke-TestCase -Id 'T3-05' -TierNum 3 -Area 'F6+F4+F5' -Name 'ActionButtons Lock/Restore + CancelRequested in Start-BackgroundTask' -Body {
            Ensure-Harness
            foreach ($bn in @('BtnExportProfile', 'BtnImportProfile', 'BtnServiceManager', 'BtnFirewallManager')) {
                Assert-True ($SyncHash.ActionButtons -contains $SyncHash.$bn) ("{0} missing from ActionButtons" -f $bn)
            }

            Start-BackgroundTask -ScriptBlock {
                for ($i = 0; $i -lt 50; $i++) {
                    if ($SyncHash.CancelRequested) {
                        Bg-Log 'T305_CANCELLED_OK'
                        break
                    }
                    Start-Sleep -Milliseconds 30
                }
            }
            Assert-Equal $SyncHash.IsRunning $true 'IsRunning not True during task'
            Assert-Equal $SyncHash.BtnApply.IsEnabled $false 'ActionButtons not locked'
            Assert-Equal $SyncHash.BtnServiceManager.IsEnabled $false 'BtnServiceManager not locked'
            Assert-Equal $SyncHash.BtnFirewallManager.IsEnabled $false 'BtnFirewallManager not locked'
            Assert-Equal $SyncHash.BtnCancelTask.IsEnabled $true 'BtnCancelTask not enabled'

            $SyncHash.CancelRequested = $true
            Wait-BackgroundTaskComplete -TimeoutMs 15000
            Assert-Equal $SyncHash.IsRunning $false 'IsRunning not reset after cancel'
            Assert-Equal $SyncHash.BtnApply.IsEnabled $true 'Buttons not restored after cancel'
            Assert-Equal $SyncHash.BtnCancelTask.IsEnabled $false 'Cancel button remained enabled'
            Assert-Contains ($SyncHash.LogBuffer -join "`n") 'T305_CANCELLED_OK' 'Task did not observe CancelRequested'

            # Verify throwing task also restores buttons
            Start-BackgroundTask -ScriptBlock { throw 'T305_THROW_RECOVERY' }
            Wait-BackgroundTaskComplete -TimeoutMs 15000
            Assert-Equal $SyncHash.IsRunning $false 'IsRunning stuck after exception'
            Assert-Equal $SyncHash.BtnApply.IsEnabled $true 'Buttons stuck disabled after exception'
        }

        Invoke-TestCase -Id 'T3-06' -TierNum 3 -Area 'F1+F2' -Name 'build.ps1 Bundle + STA XAML/Binding Consistency in temp repo' -Body {
            $repoCopy = Join-Path $script:TestTempDir 'repo_build_t306'
            New-Item -Path $repoCopy -ItemType Directory -Force | Out-Null
            Copy-Item -Path (Join-Path $WorkspaceRoot 'src') -Destination (Join-Path $repoCopy 'src') -Recurse -Force
            foreach ($rf in @('build.ps1', 'apps.json', 'optimizer_config.json', 'optimizer.ico')) {
                $sp = Join-Path $WorkspaceRoot $rf
                if (Test-Path $sp) { Copy-Item -Path $sp -Destination (Join-Path $repoCopy $rf) -Force }
            }
            $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repoCopy 'build.ps1') -SkipExe 2>&1
            Assert-Equal $LASTEXITCODE 0 ("build.ps1 -SkipExe failed: {0}" -f ($out -join ' '))
            $bundlePath = Join-Path $repoCopy 'Win11_Optimizer_GUI.ps1'
            Assert-True (Test-Utf8Bom $bundlePath) 'Generated bundle missing UTF-8 BOM'
            $astRes = Test-Ps51Ast $bundlePath
            Assert-Equal $astRes.Errors.Count 0 'Generated bundle has PS5.1 AST errors'
            $bTxt = [System.IO.File]::ReadAllText($bundlePath, [System.Text.Encoding]::UTF8)
            Assert-Contains $bTxt 'v7.1' 'Generated bundle missing v7.1 marker'
        }

        Invoke-TestCase -Id 'T3-07' -TierNum 3 -Area 'F2+F3+F6' -Name 'Legacy v7.0 Config Migration + Theme Toggle + Save + Profile Round-Trip' -Body {
            Ensure-Harness
            $v70Json = [System.IO.File]::ReadAllText((Join-Path $WorkspaceRoot 'optimizer_config.json'), [System.Text.Encoding]::UTF8)
            # Strip AppTheme to simulate v7.0 config regardless of repo version
            $v70Obj = $v70Json | ConvertFrom-Json
            if ($null -ne $v70Obj.PSObject.Properties['AppTheme']) { $v70Obj.PSObject.Properties.Remove('AppTheme') }
            $tmpCfg = Join-Path $script:TestTempDir 't3_07_cfg.json'
            $v70Obj | ConvertTo-Json -Depth 3 | Set-Content -Path $tmpCfg -Encoding UTF8

            $origCfg = $script:ConfigFilePath
            try {
                $script:ConfigFilePath = $tmpCfg
                Apply-AppTheme 'Dark'
                Load-UserConfig -silent $true
                Assert-Equal $script:CurrentAppTheme 'Light' 'Legacy v7.0 load did not default to Light'

                Apply-AppTheme 'Dark'
                Save-UserConfig
                $tmpProf = Join-Path $script:TestTempDir 't3_07_prof.json'
                Assert-True ([bool](Export-UserProfile $tmpProf)) 'Export profile failed'

                Apply-AppTheme 'Light'
                Load-UserConfig -silent $true
                Assert-Equal $script:CurrentAppTheme 'Dark' 'Save+Load config lost Dark AppTheme'

                Apply-AppTheme 'Light'
                Assert-True ([bool](Import-UserProfile $tmpProf)) 'Import profile failed'
                Assert-Equal $script:CurrentAppTheme 'Dark' 'Import profile lost Dark AppTheme'
            } finally {
                $script:ConfigFilePath = $origCfg
            }
        }
    }

    # ==========================================================================
    # TIER 4 — Real-World Application Scenarios (5 Multi-Feature Mocked Workflows)
    # ==========================================================================
    if ($Tier -eq '4' -or $Tier -eq 'All') {
        Write-Host "`n=== TIER 4: Real-World Mocked Workflows ===" -ForegroundColor Cyan

        Invoke-TestCase -Id 'T4-01' -TierNum 4 -Area 'F1,F2,F3,F4' -Name 'Fresh v7.1 Onboarding & Dark Theme + Service Dry-Run + Profile Export' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Apply-AppTheme' -ErrorAction SilentlyContinue) 'Apply-AppTheme undefined'
            Assert-NotNull (Get-Command 'Get-ManagedServiceCatalog' -ErrorAction SilentlyContinue) 'Get-ManagedServiceCatalog undefined'
            Assert-NotNull (Get-Command 'Invoke-ServiceLightweightApply' -ErrorAction SilentlyContinue) 'Invoke-ServiceLightweightApply undefined'
            Assert-NotNull (Get-Command 'Export-UserProfile' -ErrorAction SilentlyContinue) 'Export-UserProfile undefined'

            Apply-AppTheme 'Light' | Out-Null
            Load-UserConfig -silent $true
            Invoke-ButtonClick $SyncHash.BtnAppThemeToggle
            Assert-Equal $script:CurrentAppTheme 'Dark' 'BtnAppThemeToggle click did not switch to Dark'

            $svcEnt = Get-InlineXamlEntries | Where-Object { $_.VarName -eq 'svcXaml' } | Select-Object -First 1
            Assert-NotNull $svcEnt '$svcXaml missing in 06_Tab4_Maintenance.ps1'
            [xml]$svcDoc = $svcEnt.XmlText
            $svcWin = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $svcDoc))
            try {
                Apply-WindowTheme $svcWin 'Dark' | Out-Null
                Assert-Equal (Get-BrushHex $svcWin.Background) (Get-ThemePalette 'Dark')['BrushWindowBg'].ToUpper() 'Service window not Dark'
            } finally {
                $svcWin.Close()
            }

            $cat = @(Get-ManagedServiceCatalog | Select-Object -First 3)
            $dryRes = Invoke-ServiceLightweightApply -Services $cat -DryRun
            Assert-NotNull $dryRes 'Dry-run returned null'

            $CmbScale.SelectedIndex = 1
            $CmbDnsProvider.SelectedIndex = 1
            $ChkFastDns.IsChecked = $true
            $ChkPowerGame.IsChecked = $true
            $profPath = Join-Path $script:TestTempDir 't4_01_onboarding.json'
            Assert-True ([bool](Export-UserProfile $profPath)) 'Profile export failed'
            $parsed = Get-Content -Path $profPath -Raw -Encoding UTF8 | ConvertFrom-Json
            Assert-Equal $parsed.ProfileVersion '7.1' 'Invalid ProfileVersion'
            Assert-Equal $parsed.AppTheme 'Dark' 'Exported AppTheme not Dark'
            Assert-Equal ([int]$parsed.ScaleIndex) 1 'ScaleIndex mismatch'
            Assert-Equal ([int]$parsed.DnsIndex) 1 'DnsIndex mismatch'
        }

        Invoke-TestCase -Id 'T4-02' -TierNum 4 -Area 'F2,F3,F5' -Name 'Security Hardening: Port Validation + Firewall Presets + Profile Round-Trip' -Body {
            Ensure-Harness
            Assert-NotNull (Get-Command 'Test-ValidPortSpec' -ErrorAction SilentlyContinue) 'Test-ValidPortSpec undefined'
            Assert-NotNull (Get-Command 'Get-FirewallPresetCatalog' -ErrorAction SilentlyContinue) 'Get-FirewallPresetCatalog undefined'
            Assert-NotNull (Get-Command 'Invoke-FirewallRuleOperation' -ErrorAction SilentlyContinue) 'Invoke-FirewallRuleOperation undefined'
            Assert-Equal ([bool](Test-ValidPortSpec '0')) $false 'Accepted port 0'
            Assert-Equal ([bool](Test-ValidPortSpec '99999')) $false 'Accepted port 99999'
            Assert-Equal ([bool](Test-ValidPortSpec '500-100')) $false 'Accepted reversed port range'
            Assert-Equal ([bool](Test-ValidPortSpec '8080')) $true 'Rejected valid port 8080'
            Assert-Equal ([bool](Test-ValidPortSpec '9000-9010')) $true 'Rejected valid port range 9000-9010'

            Apply-AppTheme 'Dark' | Out-Null
            $fwEnt = Get-InlineXamlEntries | Where-Object { $_.VarName -eq 'fwXaml' } | Select-Object -First 1
            Assert-NotNull $fwEnt '$fwXaml missing in 07_Tab5_BackupUtils.ps1'
            [xml]$fwDoc = $fwEnt.XmlText
            $fwWin = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $fwDoc))
            try {
                Apply-WindowTheme $fwWin 'Dark'
                Assert-Equal (Get-BrushHex $fwWin.Background) (Get-ThemePalette 'Dark')['BrushWindowBg'].ToUpper() 'Firewall window not Dark'
            } finally {
                $fwWin.Close()
            }

            $presets = @(Get-FirewallPresetCatalog)
            Assert-True ($presets.Count -ge 1) 'Firewall preset catalog empty'
            $mockFw = @{}
            Invoke-InShimmedScope -FirewallStore $mockFw -Action {
                $p0 = $presets[0]
                $pName = if ($p0.PSObject.Properties['Name']) { $p0.Name } else { $p0.RuleName }
                $pPort = if ($p0.PSObject.Properties['LocalPort']) { $p0.LocalPort } else { $p0.Port }
                $null = Invoke-FirewallRuleOperation -Action 'Add' -Name $pName -Direction $p0.Direction -Protocol $p0.Protocol -Port $pPort -RuleAction $p0.Action
                $null = Invoke-FirewallRuleOperation -Action 'Add' -Name 'Win11Opt_Custom9000' -Direction 'Inbound' -Protocol 'TCP' -Port '9000-9010' -RuleAction 'Allow'
                Assert-True ($mockFw.ContainsKey('Win11Opt_Custom9000')) 'Custom rule not added'
                Assert-Equal $mockFw['Win11Opt_Custom9000'].Group 'Win11_Optimizer_Pro' 'Group mismatch'
            }

            $ChkDriverGuard.IsChecked = $true
            $profPath = Join-Path $script:TestTempDir 't4_02_sec.json'
            Assert-True ([bool](Export-UserProfile $profPath)) 'Security profile export failed'
            Apply-AppTheme 'Light'
            $ChkDriverGuard.IsChecked = $false
            Assert-True ([bool](Import-UserProfile $profPath)) 'Security profile import failed'
            Assert-Equal $script:CurrentAppTheme 'Dark' 'Dark mode not restored'
            Assert-Equal ([bool]$ChkDriverGuard.IsChecked) $true 'DriverGuard not restored'
        }

        Invoke-TestCase -Id 'T4-03' -TierNum 4 -Area 'F4,F5,F6' -Name 'Symmetric Full Restore: Mocked Services + Firewall Rules -> Tab 3 Full Cleanup' -Body {
            Ensure-Harness
            $mockSvcs = @{
                'SysMain'    = [PSCustomObject]@{ Name = 'SysMain'; StartType = 'Automatic' }
                'MapsBroker' = [PSCustomObject]@{ Name = 'MapsBroker'; StartType = 'Manual' }
            }
            $mockFw = @{
                'Host_IIS_80' = [PSCustomObject]@{ Name = 'Host_IIS_80'; Group = 'IIS'; Enabled = 'True' }
            }
            $mockReg = @{}

            Invoke-InShimmedScope -ServiceStore $mockSvcs -FirewallStore $mockFw -RegStore $mockReg -Action {
                $targets = @(
                    [PSCustomObject]@{ Name = 'SysMain'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' },
                    [PSCustomObject]@{ Name = 'MapsBroker'; TargetStartType = 'Disabled'; RecommendedStartType = 'Disabled' }
                )
                $null = Invoke-ServiceLightweightApply -Services $targets -BackupRegistryPath 'HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup'
                $null = Invoke-FirewallRuleOperation -Action 'Add' -Name 'Win11Opt_Hardening' -Direction 'Inbound' -Protocol 'TCP' -Port '445' -RuleAction 'Block'

                Assert-Equal $mockSvcs['SysMain'].StartType 'Disabled' 'SysMain not modified'
                Assert-True ($mockFw.ContainsKey('Win11Opt_Hardening')) 'Win11Opt_Hardening not added'

                foreach ($cb in $revCheckboxes) { $cb.IsChecked = $false }
                ($script:window.FindName('RevServiceOpt')).IsChecked = $true
                ($script:window.FindName('RevFirewallRules')).IsChecked = $true
                Invoke-ButtonClick $SyncHash.BtnRestore

                Assert-Equal $mockSvcs['SysMain'].StartType 'Automatic' 'SysMain not restored'
                Assert-Equal $mockSvcs['MapsBroker'].StartType 'Manual' 'MapsBroker not restored'
                Assert-True (-not $mockFw.ContainsKey('Win11Opt_Hardening')) 'Win11Opt_Hardening not removed'
                Assert-True ($mockFw.ContainsKey('Host_IIS_80')) 'Unrelated rule Host_IIS_80 was removed!'
                Assert-Equal $SyncHash.BtnApply.IsEnabled $true 'ActionButtons remained locked'
            }
        }

        Invoke-TestCase -Id 'T4-04' -TierNum 4 -Area 'F1,F2,F3,F6' -Name 'Legacy v7.0 Migration: Load -> Dark Theme -> All 5 Sub-Windows -> Save & Re-Import' -Body {
            Ensure-Harness
            $v70Obj = (Get-Content (Join-Path $WorkspaceRoot 'optimizer_config.json') -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($null -ne $v70Obj.PSObject.Properties['AppTheme']) { $v70Obj.PSObject.Properties.Remove('AppTheme') }
            $legacyCfg = Join-Path $script:TestTempDir 't4_04_v70.json'
            $v70Obj | ConvertTo-Json -Depth 3 | Set-Content -Path $legacyCfg -Encoding UTF8

            $origCfg = $script:ConfigFilePath
            try {
                Apply-AppTheme 'Dark' | Out-Null
                $script:ConfigFilePath = $legacyCfg
                Load-UserConfig -silent $true
                Assert-Equal $script:CurrentAppTheme 'Light' 'Legacy load did not default to Light'
                Apply-AppTheme 'Dark' | Out-Null

                $entries = Get-InlineXamlEntries
                foreach ($sv in @('dlgXaml', 'procXaml', 'lfXaml', 'svcXaml', 'fwXaml')) {
                    $ent = $entries | Where-Object { $_.VarName -eq $sv } | Select-Object -First 1
                    Assert-NotNull $ent ("Missing sub-window XAML: {0}" -f $sv)
                    [xml]$doc = $ent.XmlText
                    $sw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
                    try {
                        Apply-WindowTheme $sw 'Dark'
                        Assert-True ($sw.Resources.Contains('BrushWindowBg')) ("{0} missing BrushWindowBg" -f $sv)
                    } finally {
                        $sw.Close()
                    }
                }

                Save-UserConfig
                $migratedProf = Join-Path $script:TestTempDir 't4_04_migrated.json'
                Assert-True ([bool](Export-UserProfile $migratedProf)) 'Export migrated profile failed'
                Apply-AppTheme 'Light'
                Assert-True ([bool](Import-UserProfile $migratedProf)) 'Import migrated profile failed'
                Assert-Equal $script:CurrentAppTheme 'Dark' 'Migrated Dark theme not preserved'
            } finally {
                $script:ConfigFilePath = $origCfg
            }
        }

        Invoke-TestCase -Id 'T4-05' -TierNum 4 -Area 'F1,F4,F5,F6' -Name 'Stability & Cancellation: Async Lock, Cancel, Error-Stream, Shutdown Dispatcher, Zero OS Diff' -Body {
            Ensure-Harness
            $SyncHash.LogBuffer.Clear()
            Start-BackgroundTask -ScriptBlock {
                for ($i = 0; $i -lt 50; $i++) {
                    if ($SyncHash.CancelRequested) { Bg-Log 'T405_STEP_CANCELLED'; break }
                    Start-Sleep -Milliseconds 30
                }
            }
            Assert-Equal $SyncHash.IsRunning $true 'IsRunning false during workflow'
            Assert-Equal $SyncHash.BtnServiceManager.IsEnabled $false 'Service button not locked'
            Assert-Equal $SyncHash.BtnFirewallManager.IsEnabled $false 'Firewall button not locked'
            $SyncHash.CancelRequested = $true
            Wait-BackgroundTaskComplete -TimeoutMs 15000
            Assert-Equal $SyncHash.IsRunning $false 'IsRunning not reset after cancel'
            Assert-Contains ($SyncHash.LogBuffer -join "`n") 'T405_STEP_CANCELLED' 'Cancel log missing'

            $nonTermMarker = 'T405_NONTERM_' + [Guid]::NewGuid().ToString('N')
            $termMarker    = 'T405_TERM_' + [Guid]::NewGuid().ToString('N')
            $errSb = [scriptblock]::Create("Write-Error `"$nonTermMarker`"; throw `"$termMarker`"")
            Start-BackgroundTask -ScriptBlock $errSb
            Wait-BackgroundTaskComplete -TimeoutMs 15000
            Assert-Equal $SyncHash.BtnApply.IsEnabled $true 'Buttons not restored after error task'
            $logs = $SyncHash.LogBuffer -join "`n"
            Assert-Contains $logs $nonTermMarker 'Non-terminating error not logged'
            Assert-Contains $logs $termMarker 'Terminating error not logged'

            # Shutdown dispatcher Write-UiLog check
            $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
            $ps = [powershell]::Create(); $ps.Runspace = $rs
            [void]$ps.AddScript({
                Add-Type -AssemblyName PresentationFramework, WindowsBase
                $w = New-Object System.Windows.Window; $w.Dispatcher.InvokeShutdown(); return $w
            })
            $shutWin = $ps.Invoke()[0]
            $origWin = $SyncHash.Window
            try {
                $SyncHash.Window = $shutWin
                Write-UiLog 'T405_SHUTDOWN_SAFE'
            } finally {
                $SyncHash.Window = $origWin
                try { $ps.Dispose() } catch {}
                try { $rs.Close(); $rs.Dispose() } catch {}
            }

            $post = Get-HostOsSnapshot
            Assert-ZeroHostMutation -Pre $script:PreSnapshot -Post $post
        }
    }
} finally {
    Close-TestHarness
}

# Final zero-mutation guard even if individual tiers were selected
$script:FinalSnapshot = Get-HostOsSnapshot
try {
    Assert-ZeroHostMutation -Pre $script:PreSnapshot -Post $script:FinalSnapshot
    Write-Host "`n[PASS] ZERO-MUTATION-INVARIANT: Host OS & Workspace unchanged." -ForegroundColor Green
} catch {
    Add-TestResult -Id 'INV-ZERO-MUTATION' -TierNum 0 -Area 'INVARIANT' -Name 'Host OS Zero-Mutation Invariant' -Passed $false -Reason $_.Exception.Message
}

# ==============================================================================
# 6. Summary & Exit Code
# ==============================================================================
Write-Host "`n================ VERIFICATION SUMMARY ================" -ForegroundColor Cyan
foreach ($t in @(1, 2, 3, 4)) {
    $rows = @($script:TestResults | Where-Object { $_.Tier -eq $t })
    if ($rows.Count -gt 0) {
        $p = @($rows | Where-Object { $_.Passed }).Count
        $f = $rows.Count - $p
        $color = if ($f -eq 0) { 'Green' } else { 'Red' }
        Write-Host ("  Tier {0}: {1} PASS / {2} FAIL (Total {3})" -f $t, $p, $f, $rows.Count) -ForegroundColor $color
    }
}
$totalPass = @($script:TestResults | Where-Object { $_.Passed }).Count
$totalFail = @($script:TestResults | Where-Object { -not $_.Passed }).Count
Write-Host ("  TOTAL : {0} PASS / {1} FAIL (Total {2})" -f $totalPass, $totalFail, $script:TestResults.Count) -ForegroundColor $(if ($totalFail -eq 0) { 'Green' } else { 'Red' })
Write-Host "======================================================" -ForegroundColor Cyan

if ($totalFail -gt 0 -or $script:TestResults.Count -eq 0) {
    exit 1
}
exit 0
