[CmdletBinding()]
param([switch]$Final)

$ErrorActionPreference = 'Stop'
$pandoc = if ($env:PANDOC_EXE) { $env:PANDOC_EXE } else { 'pandoc' }
if (-not (Get-Command $pandoc -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'Pandoc 3.8+ is required. Install Pandoc or set PANDOC_EXE to the executable path.'
}
$pandocVersion = @(& $pandoc --version)
if ($LASTEXITCODE -ne 0 -or $pandocVersion[0] -notmatch '^pandoc (\d+\.\d+)' -or
    [version]$Matches[1] -lt [version]'3.8') {
    throw 'Pandoc 3.8+ is required.'
}

$python = Join-Path $PSScriptRoot '.venv\Scripts\python.exe'
$pythonArgs = @()
if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
    if (Get-Command py -CommandType Application -ErrorAction SilentlyContinue) {
        $python = 'py'
        $pythonArgs = @('-3')
    } elseif (Get-Command python -CommandType Application -ErrorAction SilentlyContinue) {
        $python = 'python'
    } else {
        throw 'Python 3.10+ is required. See thesis/BUILD.md.'
    }
}

& $python @pythonArgs -c 'import sys; assert sys.version_info >= (3, 10); import docx, yaml'
if ($LASTEXITCODE -ne 0) {
    throw 'Use Python 3.10+ and install thesis/requirements.txt. See thesis/BUILD.md.'
}

$buildArgs = @((Join-Path $PSScriptRoot 'build_docx.py'), '--pandoc', $pandoc)
if ($Final) { $buildArgs += '--final' }
$encoding = [Console]::OutputEncoding
$pythonEncoding = $env:PYTHONIOENCODING
try {
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $env:PYTHONIOENCODING = 'utf-8'
    & $python @pythonArgs @buildArgs
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    [Console]::OutputEncoding = $encoding
    $env:PYTHONIOENCODING = $pythonEncoding
}
