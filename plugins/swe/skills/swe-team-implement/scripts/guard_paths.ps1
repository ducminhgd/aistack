# PreToolUse hook: ask the user before a tool call that reaches outside the project. Windows version of guard_paths.sh.
#
# It only ever answers "ask". For anything inside the project it prints nothing, so the normal permission rules apply.
# Shell commands are checked by reading their text, which catches paths written in the command but not paths built at
# run time or used by the programs the command starts.
# Written for Windows PowerShell 5.1 and later.

$ErrorActionPreference = 'Stop'

function Ask([string]$Reason) {
    $decision = @{
        hookEventName            = 'PreToolUse'
        permissionDecision       = 'ask'
        permissionDecisionReason = "swe-team-implement: $Reason"
    }
    @{ hookSpecificOutput = $decision } | ConvertTo-Json -Compress
    exit 0
}

# The full path of $Path, taken relative to $Base, following links and junctions. The target need not exist.
function Resolve-Target([string]$Path, [string]$Base, [int]$Depth = 0) {
    $Path = $Path -replace '^(\$HOME|\$\{HOME\}|\$env:USERPROFILE|\$\{env:USERPROFILE\}|%USERPROFILE%|~(?=$|[\\/]))', $HOME
    # Other Windows folders named by variable: expand them when set, and treat them as outside when not.
    if ($Path -match '^(?:\$\{?env:(\w+)\}?|%(\w+)%)(.*)$') {
        $name = "$($Matches[1])$($Matches[2])"
        $rest = $Matches[3]
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not $value) { $value = Join-Path ([IO.Path]::GetPathRoot($HOME)) "unset-variable-$name" }
        $Path = "$value$rest"
    }
    if ($Path -match '^~') { $Path = Join-Path ([IO.Path]::GetPathRoot($HOME)) "another-users-home\$($Path.Substring(1))" }
    if ($Path -match '^/([A-Za-z])(/|$)') { $Path = "$($Matches[1]):\$($Path.Substring(2))" }  # Git Bash: /c/Users
    if ($Path -match '^/tmp(/|$)') { $Path = Join-Path ([IO.Path]::GetTempPath()) $Path.Substring(4) }
    if (-not [IO.Path]::IsPathRooted($Path)) { $Path = Join-Path $Base $Path }
    elseif ($Path -match '^[\\/](?![\\/])') { $Path = Join-Path ([IO.Path]::GetPathRoot($Base)) $Path.Substring(1) }
    $full = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($full)
    $out = $root
    foreach ($part in $full.Substring($root.Length).Split([char[]]'\/', [StringSplitOptions]::RemoveEmptyEntries)) {
        $out = Join-Path $out $part
        $item = Get-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
        if ($item -and $item.LinkType -and $item.Target -and $Depth -lt 40) {
            $out = Resolve-Target ([string]@($item.Target)[0]) ([IO.Path]::GetDirectoryName($out)) ($Depth + 1)
        }
    }
    if ($out.Length -gt $root.Length) { $out = $out.TrimEnd([char[]]'\/') }
    return $out
}

function Test-Within([string]$Path, [string]$Parent) {
    $separator = [string][IO.Path]::DirectorySeparatorChar
    $prefix = $Parent.TrimEnd([char[]]'\/') + $separator
    return $Path.Equals($Parent, [StringComparison]::OrdinalIgnoreCase) -or
        $Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)
}

try {
    $event_ = [Console]::In.ReadToEnd() | ConvertFrom-Json
    if ($null -eq $event_) { Ask 'the path guard could not read this call' }
    $tool = $event_.tool_name
    $toolInput = $event_.tool_input
    $project = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { $event_.cwd }
    if (-not $project) { Ask 'the path guard does not know the project directory' }
    $cwd = if ($event_.cwd) { $event_.cwd } else { $project }
    $root = Resolve-Target $project $project

    if ($root -eq (Resolve-Target $HOME $HOME) -or $root -eq [IO.Path]::GetPathRoot($root)) {
        Ask "the project directory is $root, so nothing separates the project from your files"
    }

    $allowed = @($root, (Resolve-Target ([IO.Path]::GetTempPath()) $root))
    if ($tool -eq 'Read' -and $env:CLAUDE_PLUGIN_ROOT) { $allowed += Resolve-Target $env:CLAUDE_PLUGIN_ROOT $root }

    # The only scripts outside the project that the skill itself has to run.
    $checks = @('checks.sh', 'checks.ps1') | ForEach-Object { Resolve-Target (Join-Path $PSScriptRoot $_) $root }

    $paths = @()
    if ($tool -eq 'Bash' -or $tool -eq 'PowerShell') {
        $command = [string]$toolInput.command
        if ($command -match '(^|[\s;&|(`])(sudo|su|doas|runas|gsudo)(\s|$)' -or $command -match '-Verb\s+RunAs') {
            Ask 'the command raises privileges'
        }
        if ($tool -eq 'Bash' -and $command -match '(?m)(^|[;&|(])\s*cd\s*($|[;&|)])') {
            Ask 'the command changes to your home directory'
        }
        # Drop URLs, then split into words. Drive letters keep their colon.
        $words = ($command -replace '[A-Za-z][A-Za-z0-9+.-]+://[^\s"'']*', '') -split '[\s="''<>|;&()`,]+'
        foreach ($word in $words) {
            $word = $word -replace '^-[A-Za-z](?=([\\/~]|[A-Za-z]:))', ''
            if (-not $word -or $word -match '^/([A-Za-z?]{1,2})(:|$)') { continue }  # a Windows switch such as /c
            # Keep the host side of a volume mapping. The colon in $env:NAME is part of the path.
            if ($word -notmatch '^\$\{?env:') { $word = $word -replace '^([A-Za-z]:[^:]*|[^:]{2,}):.*$', '$1' }
            $isPath = $word -match '^([\\/]|[A-Za-z]:|~|\$HOME|\$\{HOME\}|\$\{?env:(USERPROFILE|APPDATA|LOCALAPPDATA|HOMEPATH|ProgramData|ProgramFiles|SystemRoot|windir)\b|%USERPROFILE%|%APPDATA%)' -or
                $word -match '(^|[\\/])\.\.($|[\\/])'
            if ($isPath -and $checks -notcontains (Resolve-Target $word $cwd)) { $paths += $word }
        }
    }
    else {
        foreach ($key in 'file_path', 'notebook_path', 'path') {
            if ($toolInput.$key) { $paths += [string]$toolInput.$key }
        }
        if ($tool -eq 'Glob' -and [string]$toolInput.pattern -match '^([\\/]|[A-Za-z]:|~|\.\.)') { $paths += $toolInput.pattern }
    }

    foreach ($path in $paths) {
        if ($path -match '^(/dev/(null|stdin|stdout|stderr)|NUL)$') { continue }
        $target = Resolve-Target $path $cwd
        if (-not ($allowed | Where-Object { Test-Within $target $_ })) { Ask "$tool reaches outside the project: $path" }
    }
}
catch {
    Ask "the path guard could not check this call ($($_.Exception.GetType().Name))"
}
exit 0
