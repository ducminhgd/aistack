# Formatting, linting, unit tests and Trivy scans for swe-team-implement. Windows version of checks.sh.
#
#   checks.ps1 format-file   PostToolUse hook: format and lint the file that was just edited.
#   checks.ps1 gate          PreToolUse hook: before `git push`, run tests and scans; ask the user if any did not pass.
#   checks.ps1 all [BASE]    Lint the files changed since BASE (default HEAD), run tests and scans, print the results.
#
# What runs is detected from the project, never read from a command file, so editing a file in the repository cannot
# add a command to these hooks. Tests and Docker builds still run the project's own code: use on trusted repositories.
# Written for Windows PowerShell 5.1 and later.
param([string]$Mode = 'all', [string]$Base = 'HEAD')

$env:TRIVY_DISABLE_TELEMETRY = 'true'
$env:TRIVY_SKIP_VERSION_CHECK = 'true'
$WorkDir = '.team-implement'
$script:results = @()

function Test-Tool([string]$Name) { [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

function Add-Result([string]$Status, [string]$Name, [string]$Detail) {
    $script:results += [pscustomobject]@{ Status = $Status; Name = $Name; Detail = $Detail }
}

function Format-Result($Result, [int]$Tail = 3000) {
    $detail = [string]$Result.Detail
    if ($detail.Length -gt $Tail) { $detail = $detail.Substring($detail.Length - $Tail) }
    '{0,-8}{1}: {2}' -f $Result.Status, $Result.Name, $detail
}

# Run a command in the project; return its exit code and combined output.
function Invoke-Command_([string[]]$Command) {
    Push-Location -LiteralPath $script:root
    try {
        $global:LASTEXITCODE = 0
        $rest = @($Command | Select-Object -Skip 1)
        $output = & $Command[0] @rest 2>&1 | ForEach-Object { "$_" } | Out-String
        return @{ Code = $global:LASTEXITCODE; Output = $output.Trim() }
    }
    catch { return @{ Code = 127; Output = "$_" } }
    finally { Pop-Location }
}

function Get-LocalBin([string]$Name) {
    $path = Join-Path $script:root "node_modules\.bin\$Name.cmd"
    if (Test-Path -LiteralPath $path) { $path }
}

function Test-Mentions([string]$File, [string]$Text) {
    $path = Join-Path $script:root $File
    (Test-Path -LiteralPath $path) -and [bool](Select-String -LiteralPath $path -SimpleMatch $Text -Quiet)
}

function Test-ProjectFile([string]$Name) { Test-Path -Path (Join-Path $script:root $Name) }

# The format command for a file, only where the project or the language sets a style.
function Get-Formatter([string]$File) {
    switch -Regex ($File) {
        '\.py$' {
            if ((Test-ProjectFile 'ruff.toml') -or (Test-ProjectFile '.ruff.toml') -or (Test-Mentions 'pyproject.toml' '[tool.ruff')) {
                return @('ruff', 'format', $File)
            }
        }
        '\.go$' { return @('gofmt', '-w', $File) }
        '\.rs$' { return @('rustfmt', $File) }
        '\.(c|h|cc|cpp|hpp)$' { if (Test-ProjectFile '.clang-format') { return @('clang-format', '-i', $File) } }
        '\.(js|jsx|ts|tsx|css)$' {
            $prettier = Get-LocalBin 'prettier'
            if ($prettier -and ((Test-ProjectFile '.prettierrc*') -or (Test-ProjectFile 'prettier.config.*') -or (Test-Mentions 'package.json' '"prettier"'))) {
                return @($prettier, '--write', $File)
            }
        }
    }
}

function Get-Linter([string]$File) {
    switch -Regex ($File) {
        '\.py$' { return @('ruff', 'check', $File) }
        '\.go$' {
            $folder = (Split-Path $File -Parent).Substring($script:root.Length).TrimStart('\', '/') -replace '\\', '/'
            return @('go', 'vet', "./$folder")
        }
        '\.(js|jsx|ts|tsx)$' { $eslint = Get-LocalBin 'eslint'; if ($eslint) { return @($eslint, $File) } }
        '\.sh$' { return @('shellcheck', $File) }
        '\.ps1$' { if (Test-Tool 'Invoke-ScriptAnalyzer') { return @('Invoke-ScriptAnalyzer', $File) } }
        '\.(c|h|cc|cpp|hpp)$' { if (Test-ProjectFile 'build\compile_commands.json') { return @('clang-tidy', '-p', 'build', $File) } }
    }
}

function Get-Relative([string]$File) { $File.Substring($script:root.Length).TrimStart('\', '/') -replace '\\', '/' }

function Test-Frozen([string]$File) {
    $relative = Get-Relative $File
    foreach ($listing in Get-ChildItem -Path (Join-Path $script:root "$WorkDir\*\frozen.txt") -ErrorAction SilentlyContinue) {
        foreach ($entry in Get-Content -LiteralPath $listing.FullName) {
            $entry = $entry.Trim().TrimEnd('\', '/') -replace '\\', '/'
            if ($entry -and ($relative -eq $entry -or $relative -like "$entry/*")) { return $true }
        }
    }
    return $false
}

function Invoke-Lint([string]$File) {
    $name = "lint $(Get-Relative $File)"
    $command = @(Get-Linter $File)
    if (-not $command) { Add-Result 'SKIPPED' $name 'no linter known for this file'; return }
    if (-not (Test-Tool $command[0])) { Add-Result 'SKIPPED' $name "$($command[0]) is not installed"; return }
    $run = Invoke-Command_ $command
    $findings = $command[0] -eq 'Invoke-ScriptAnalyzer' -and $run.Output
    if ($run.Code -eq 0 -and -not $findings) { Add-Result 'PASS' $name $run.Output }
    else { Add-Result 'FAIL' $name ("lint failed: $($run.Output)") }
}

function Invoke-Tests([string[]]$Command) {
    $run = Invoke-Command_ $Command
    $status = if ($run.Code -eq 0) { 'PASS' } else { 'FAIL' }
    # pytest and unittest exit with 5 when they collect no tests; Python before 3.12 exits with 0.
    if ($run.Code -eq 5 -or $run.Output -match '(?m)^Ran 0 tests') { $status = 'SKIPPED' }
    Add-Result $status ($Command -join ' ') $run.Output
}

function Invoke-UnitTests {
    $makefile = Join-Path $script:root 'Makefile'
    if ((Test-Path -LiteralPath $makefile) -and (Select-String -LiteralPath $makefile -Pattern '^test\s*:(?!=)' -Quiet)) {
        Invoke-Tests @('make', 'test')
        return
    }
    $before = $script:results.Count
    if (Test-ProjectFile 'go.mod') { Invoke-Tests @('go', 'test', './...') }
    if (Test-ProjectFile 'Cargo.toml') { Invoke-Tests @('cargo', 'test') }
    $package = Join-Path $script:root 'package.json'
    if (Test-Path -LiteralPath $package) {
        try { if ((Get-Content -LiteralPath $package -Raw | ConvertFrom-Json).scripts.test) { Invoke-Tests @('npm', 'test') } }
        catch { Add-Result 'SKIPPED' 'npm test' 'package.json could not be read' }
    }
    if ((Test-ProjectFile 'pytest.ini') -or (Test-ProjectFile 'pyproject.toml') -or (Test-ProjectFile 'setup.py') -or (Test-ProjectFile 'tests')) {
        $venv = Join-Path $script:root '.venv\Scripts\pytest.exe'
        if (Test-Path -LiteralPath $venv) { Invoke-Tests @($venv, '-q') }
        elseif (Test-ProjectFile 'uv.lock') { Invoke-Tests @('uv', 'run', 'pytest', '-q') }
        elseif (Test-Tool 'pytest') { Invoke-Tests @('pytest', '-q') }
        else { Invoke-Tests @('python', '-m', 'unittest') }
    }
    if (Test-ProjectFile 'build\CTestTestfile.cmake') { Invoke-Tests @('ctest', '--test-dir', 'build', '--output-on-failure') }
    if ($script:results.Count -eq $before) { Add-Result 'SKIPPED' 'unit tests' 'no test command detected' }
}

function Invoke-Trivy([string]$Name, [string]$ReportName, [string[]]$Arguments) {
    $folder = Join-Path $script:root "$WorkDir\scan"
    New-Item -ItemType Directory -Force -Path $folder | Out-Null
    $report = Join-Path $folder $ReportName
    Remove-Item -LiteralPath $report -ErrorAction SilentlyContinue  # a stale report must never stand in for this run
    $run = Invoke-Command_ (@('trivy') + $Arguments + @('--format', 'json', '--output', $report))
    $count = $null
    try {
        $parsed = Get-Content -LiteralPath $report -Raw -ErrorAction Stop | ConvertFrom-Json
        $count = 0
        foreach ($result in @($parsed.Results)) {
            $findings = @($result.Vulnerabilities) + @($result.Secrets) + @($result.Misconfigurations)
            $count += @($findings | Where-Object { $_.Severity -in 'CRITICAL', 'HIGH' }).Count
        }
    }
    catch { $count = $null }
    if ($run.Code -ne 0 -or $null -eq $count) { Add-Result 'SKIPPED' $Name "not scanned, trivy failed: $($run.Output)"; return }
    $status = if ($count) { 'FAIL' } else { 'PASS' }
    Add-Result $status $Name "$count CRITICAL/HIGH, report: $WorkDir/scan/$ReportName"
}

function Invoke-SecurityScan {
    if (-not (Test-Tool 'trivy')) { Add-Result 'SKIPPED' 'trivy' 'not scanned, trivy is not installed'; return }
    Invoke-Trivy 'trivy source' 'source.json' @('fs', '--scanners', 'vuln,secret,misconfig', '--skip-dirs', $WorkDir, '.')
    $index = 0
    $files = (Invoke-Command_ @('git', 'ls-files', '-co', '--exclude-standard')).Output -split "`r?`n"
    foreach ($file in $files) {
        $leaf = ($file -split '/')[-1]
        if ($leaf -like '*.dockerignore' -or -not ($leaf -like 'Dockerfile*' -or $leaf -like '*.Dockerfile')) { continue }
        if (-not (Test-Path -LiteralPath (Join-Path $script:root $file))) { continue }
        $tag = "swe-team-implement-scan-${index}:local"
        $context = Split-Path $file -Parent
        if (-not $context) { $context = '.' }
        $build = Invoke-Command_ @('docker', 'build', '-f', $file, '-t', $tag, $context)
        if ($build.Code -eq 0) { Invoke-Trivy "trivy image $file" "image-$index.json" @('image', $tag) }
        else { Add-Result 'SKIPPED' "trivy image $file" "not scanned, image did not build: $($build.Output)" }
        $index++
    }
}

function Set-Root([string]$Fallback) {
    $folder = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } elseif ($Fallback) { $Fallback } else { '.' }
    $script:root = (Resolve-Path -LiteralPath $folder).ProviderPath.TrimEnd('\', '/')
}

function Write-Ask([string]$Reason) {
    $decision = @{ hookEventName = 'PreToolUse'; permissionDecision = 'ask'; permissionDecisionReason = $Reason }
    @{ hookSpecificOutput = $decision } | ConvertTo-Json -Compress
}

switch ($Mode) {
    'format-file' {
        $event_ = [Console]::In.ReadToEnd() | ConvertFrom-Json
        Set-Root $event_.cwd
        $path = $event_.tool_input.file_path
        if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { exit 0 }
        $file = (Resolve-Path -LiteralPath $path).ProviderPath
        $relative = Get-Relative $file
        if (-not $file.StartsWith($script:root, [StringComparison]::OrdinalIgnoreCase) -or $relative -like "$WorkDir/*") { exit 0 }
        $format = @(Get-Formatter $file)
        if ($format -and (Test-Tool $format[0]) -and -not (Test-Frozen $file)) { Invoke-Command_ $format | Out-Null }
        Invoke-Lint $file
        $failed = @($script:results | Where-Object Status -eq 'FAIL')
        if ($failed) {
            [Console]::Error.WriteLine(($failed | ForEach-Object { Format-Result $_ }) -join "`n")
            exit 2  # exit 2 hands the message back to the agent that made the edit
        }
    }
    'gate' {
        $event_ = [Console]::In.ReadToEnd() | ConvertFrom-Json
        if ([string]$event_.tool_input.command -notmatch '(?<![\w-])git(\.exe)?(\s+-[Cc]\s+\S+)*\s+push(?![\w-])') { exit 0 }
        try {
            Set-Root $event_.cwd
            Invoke-UnitTests
            Invoke-SecurityScan
        }
        catch { Add-Result 'SKIPPED' 'checks' "$_" }
        $notPassed = @($script:results | Where-Object Status -ne 'PASS')
        if ($notPassed) {
            Write-Ask ("swe-team-implement, before push:`n" + (($notPassed | ForEach-Object { Format-Result $_ 300 }) -join "`n"))
        }
    }
    'all' {
        Set-Root
        $diff = Invoke-Command_ @('git', 'diff', '--name-only', $Base)
        $new = Invoke-Command_ @('git', 'ls-files', '-o', '--exclude-standard')
        if ($diff.Code -ne 0 -or $new.Code -ne 0) { [Console]::Error.WriteLine("cannot list changed files: $($diff.Output)"); exit 1 }
        foreach ($name in (($diff.Output + "`n" + $new.Output) -split "`r?`n" | Where-Object { $_ } | Select-Object -Unique)) {
            $file = Join-Path $script:root ($name -replace '/', [IO.Path]::DirectorySeparatorChar)
            if ((Test-Path -LiteralPath $file -PathType Leaf) -and (Get-Linter $file)) { Invoke-Lint $file }
        }
        Invoke-UnitTests
        Invoke-SecurityScan
        $script:results | ForEach-Object { Format-Result $_ }
        if ($script:results | Where-Object Status -eq 'FAIL') { exit 1 }
    }
    default { [Console]::Error.WriteLine('usage: checks.ps1 format-file | gate | all [BASE]'); exit 2 }
}
exit 0
