# Generic PowerShell Profile

function home {
    Set-Location $HOME;
}

function cleanBranches {
    git branch --merged | Select-String -Pattern '^(?!.*(master|dev|release|main)).*$' | ForEach-Object { git branch -d $_.ToString().Trim() }
}

function stopAllDockerContainers {
    docker stop $(docker ps -a -q)
}

function Write-BranchName () {
    try {
        $branch = git rev-parse --abbrev-ref HEAD

        if ($branch -eq "HEAD") {
            # we're probably in detached HEAD state, so print the SHA
            $branch = git rev-parse --short HEAD
            Write-Host " ($branch)" -ForegroundColor "red"
        }
        else {
            # we're on an actual branch, so print it
            Write-Host " ($branch)" -ForegroundColor "blue"
        }
    } catch {
        # we'll end up here if we're in a newly initiated git repo
        Write-Host " (no branches yet)" -ForegroundColor "yellow"
    }
}

function prompt {
    $base = "PS "
    $path = "$($executionContext.SessionState.Path.CurrentLocation)"
    $userPrompt = "$('>' * ($nestedPromptLevel + 1)) "

    Write-Host "`n$base" -NoNewline

    if (Test-Path .git) {
        Write-Host $path -NoNewline -ForegroundColor "green"
        Write-BranchName
    }
    else {
        # we're not in a repo so don't bother displaying branch name/sha
        Write-Host $path -ForegroundColor "green"
    }

    return $userPrompt
}

function localClaude {
  lms server start --port 1234
  lms load google/gemma-4-31b --context-length 30000
  $env:ANTHROPIC_BASE_URL="http://localhost:1234"
  $env:ANTHROPIC_AUTH_TOKEN="lmstudio"
  claude --model google/gemma-4-31b
}

$nvimconfig = "$HOME\.config\nvim\init.lua"

# Source work-specific configuration if it exists
# $PSScriptRoot is the directory containing the profile script
if (Test-Path "$PSScriptRoot\work.ps1") {
    . "$PSScriptRoot\work.ps1"
}

function Optimize-DockerVhd {
    [CmdletBinding()]
    param (
        [string]$VhdPath
    )

    # 1. Verify Administrator privileges (required for diskpart)
    $currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Error "This function must be run in an Administrator PowerShell window."
        return
    }

    # 2. Auto-detect the Docker VHDX path if none was provided
    if (-not $VhdPath) {
        $possiblePaths = @(
            "$env:LOCALAPPDATA\Docker\wsl\data\ext4.vhdx",
            "$env:LOCALAPPDATA\Docker\wsl\disk\docker_data.vhdx"
        )
        $VhdPath = $possiblePaths | Where-Object { Test-Path $_ } | Select-Object -First 1

        if (-not $VhdPath) {
            Write-Error "Could not automatically find Docker's .vhdx file. Pass it manually using -VhdPath 'C:\path\to\file.vhdx'."
            return
        }
    }
    elseif (-not (Test-Path $VhdPath)) {
        Write-Error "File not found at: $VhdPath"
        return
    }

    $beforeSize = [math]::Round((Get-Item $VhdPath).Length / 1GB, 2)
    Write-Host "Target VHDX: $VhdPath" -ForegroundColor Cyan
    Write-Host "Current size: $beforeSize GB" -ForegroundColor Cyan

    # 3. Stop Docker Desktop if it is currently running
    if (Get-Process -Name "Docker Desktop" -ErrorAction SilentlyContinue) {
        Write-Host "Stopping Docker Desktop..." -ForegroundColor Yellow
        Stop-Process -Name "Docker Desktop" -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
    }

    # 4. Shut down WSL so the VHDX is completely detached
    Write-Host "Shutting down WSL..." -ForegroundColor Yellow
    wsl --shutdown
    Start-Sleep -Seconds 2

    # 5. Create a temporary diskpart script and execute it
    $tempScript = [System.IO.Path]::GetTempFileName()
    @"
select vdisk file="$VhdPath"
attach vdisk readonly
compact vdisk
detach vdisk
exit
"@ | Set-Content -Path $tempScript -Encoding ASCII

    Write-Host "Compacting virtual disk via Diskpart (this may take a few minutes)..." -ForegroundColor Yellow
    try {
        diskpart /s $tempScript
    }
    finally {
        Remove-Item -Path $tempScript -Force -ErrorAction SilentlyContinue
    }

    # 6. Report space saved
    $afterSize = [math]::Round((Get-Item $VhdPath).Length / 1GB, 2)
    $saved = [math]::Round($beforeSize - $afterSize, 2)
    Write-Host "`nDone! New size: $afterSize GB (Reclaimed: $saved GB)" -ForegroundColor Green
}
