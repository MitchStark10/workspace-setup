# Windows Setup Script

Write-Host "Starting Windows environment setup..." -ForegroundColor Cyan

# 0. Dotfiles Symlinking
Write-Host "Setting up dotfiles..." -ForegroundColor Cyan
$REPO_BASHRC = Join-Path $PSScriptRoot ".bashrc"
$HOME_BASHRC = Join-Path $HOME ".bashrc"

if (Test-Path $REPO_BASHRC) {
    $item = Get-Item $HOME_BASHRC -ErrorAction SilentlyContinue
    if ($item -and $item.Attributes -match "ReparsePoint") {
        Write-Host ".bashrc is already a symlink." -ForegroundColor Green
    } else {
        if (Test-Path $HOME_BASHRC) {
            Write-Host "Backing up existing .bashrc to .bashrc.bak" -ForegroundColor Yellow
            Move-Item $HOME_BASHRC "$HOME_BASHRC.bak" -Force
        }
        Write-Host "Creating symlink for .bashrc..." -ForegroundColor Yellow
        New-Item -Path $HOME_BASHRC -ItemType SymbolicLink -Value $REPO_BASHRC
    }
} else {
    Write-Host "Warning: .bashrc not found in repo, skipping symlink." -ForegroundColor Gray
}

# Setup nvim config symlinks (init.lua, lua/, lazy-lock.json)
$NVIM_CONFIG_DIR = Join-Path $HOME ".config\nvim"
if (!(Test-Path $NVIM_CONFIG_DIR)) {
    New-Item -Path $NVIM_CONFIG_DIR -ItemType Directory -Force | Out-Null
}

function Link-NvimFile {
    param([string]$Name)
    $repoPath = Join-Path $PSScriptRoot $Name
    $targetPath = Join-Path $NVIM_CONFIG_DIR $Name

    if (!(Test-Path $repoPath)) {
        Write-Host "Warning: $Name not found in repo, skipping symlink." -ForegroundColor Gray
        return
    }

    $item = Get-Item $targetPath -ErrorAction SilentlyContinue
    if ($item -and $item.Attributes -match "ReparsePoint") {
        Write-Host "$Name is already a symlink." -ForegroundColor Green
    } else {
        if (Test-Path $targetPath) {
            Write-Host "Backing up existing $Name to $Name.bak" -ForegroundColor Yellow
            Move-Item $targetPath "$targetPath.bak" -Force
        }
        Write-Host "Creating symlink for $Name..." -ForegroundColor Yellow
        New-Item -Path $targetPath -ItemType SymbolicLink -Value $repoPath | Out-Null
    }
}

Link-NvimFile "init.lua"
Link-NvimFile "lua"
Link-NvimFile "lazy-lock.json"

# Ensure Windows Neovim resolves .config\nvim
$LOCALAPPDATA_NVIM = Join-Path $env:LOCALAPPDATA "nvim"
$item = Get-Item $LOCALAPPDATA_NVIM -ErrorAction SilentlyContinue
if ($item -and $item.Attributes -match "ReparsePoint") {
    Write-Host "AppData\Local\nvim is already a junction/symlink." -ForegroundColor Green
} else {
    if (Test-Path $LOCALAPPDATA_NVIM) {
        Write-Host "Backing up existing AppData\Local\nvim to nvim.old" -ForegroundColor Yellow
        Move-Item $LOCALAPPDATA_NVIM "$LOCALAPPDATA_NVIM.old" -Force
    }
    Write-Host "Creating junction from AppData\Local\nvim to $NVIM_CONFIG_DIR..." -ForegroundColor Yellow
    New-Item -Path $LOCALAPPDATA_NVIM -ItemType Junction -Value $NVIM_CONFIG_DIR | Out-Null
}

$xdgConfig = Join-Path $HOME ".config"
if ([Environment]::GetEnvironmentVariable("XDG_CONFIG_HOME", "User") -ne $xdgConfig) {
    [Environment]::SetEnvironmentVariable("XDG_CONFIG_HOME", $xdgConfig, "User")
}

# Ensure Winget is available
if (!(Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Error "winget not found. Please install it from the Microsoft Store."
    exit 1
}

# Detect native OS CPU architecture
$rawArch = $null
try {
    $osArch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture
    if ($null -ne $osArch) {
        $rawArch = "$osArch"
    }
} catch {
    $rawArch = $null
}

if ([string]::IsNullOrWhiteSpace($rawArch)) {
    try {
        $rawArch = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" -Name PROCESSOR_ARCHITECTURE -ErrorAction Stop).PROCESSOR_ARCHITECTURE
    } catch {
        $rawArch = $null
    }
}

if ([string]::IsNullOrWhiteSpace($rawArch)) {
    $rawArch = if ($env:PROCESSOR_ARCHITEW6432) {
        $env:PROCESSOR_ARCHITEW6432
    } else {
        $env:PROCESSOR_ARCHITECTURE
    }
}

if ([string]::IsNullOrWhiteSpace($rawArch)) {
    Write-Error "Unable to detect CPU architecture."
    exit 1
}

switch ($rawArch.ToLowerInvariant()) {
    "arm64" {
        $WINGET_ARCH = "arm64"
        $ZIG_TARGET = "aarch64-windows-gnu"
    }
    { $_ -in @("x64", "amd64", "x86_64") } {
        $WINGET_ARCH = "x64"
        $ZIG_TARGET = "x86_64-windows-gnu"
    }
    "x86" {
        $WINGET_ARCH = "x86"
        $ZIG_TARGET = "x86-windows-gnu"
    }
    default {
        Write-Error "Unsupported CPU architecture: $rawArch"
        exit 1
    }
}
Write-Host "Detected CPU architecture: $WINGET_ARCH" -ForegroundColor Cyan

function Install-WingetPackage {
    param([string]$Id, [string]$Name, [string]$Architecture)
    Write-Host "Checking for $Name..." -ForegroundColor Gray
    $check = winget list --id $Id -e
    if (($check -match $Id) -and !$Architecture) {
        Write-Host "$Name is already installed." -ForegroundColor Green
    } else {
        Write-Host "Installing $Name..." -ForegroundColor Yellow
        $args = @("install", "--id", $Id, "-e", "--silent", "--accept-source-agreements", "--accept-package-agreements")
        if ($Architecture) {
            $args += @("--architecture", $Architecture, "--force")
        }
        winget @args
    }
}

# 1. Git
Install-WingetPackage "Git.Git" "Git"

# 2. NVM for Windows
Install-WingetPackage "CoreyButler.NVMforWindows" "NVM for Windows"
# Note: Requires a new shell to use 'nvm' immediately, but we'll attempt to use it if found
if (Get-Command nvm -ErrorAction SilentlyContinue) {
    Write-Host "Installing Node LTS..." -ForegroundColor Yellow
    nvm install lts
    nvm use lts
}

# 3. Dev Containers CLI
if (Get-Command npm -ErrorAction SilentlyContinue) {
    if (Get-Command devcontainer -ErrorAction SilentlyContinue) {
        Write-Host "Dev Containers CLI is already installed." -ForegroundColor Green
    } else {
        Write-Host "Installing Dev Containers CLI..." -ForegroundColor Yellow
        npm install --global @devcontainers/cli
    }
} else {
    Write-Warning "npm is unavailable. Restart the terminal after installing NVM, then rerun this script to install the Dev Containers CLI."
}

# 4. .NET SDKs (8 and 10)
Install-WingetPackage "Microsoft.DotNet.SDK.8" ".NET SDK 8"
Install-WingetPackage "Microsoft.DotNet.SDK.10" ".NET SDK 10"

# 5. Python
Install-WingetPackage "Python.Python.3.12" "Python"

# 6. LLVM/Clang (required by nvim-treesitter to compile parsers)
# Keep the compiler native so parsers match native Neovim ($WINGET_ARCH).
Install-WingetPackage "LLVM.LLVM" "LLVM/Clang" -Architecture $WINGET_ARCH
Install-WingetPackage "zig.zig" "Zig" -Architecture $WINGET_ARCH
Install-WingetPackage "tree-sitter.tree-sitter-cli" "Tree-sitter CLI" -Architecture $WINGET_ARCH

# 7. uv (Astral)
if (!(Get-Command uv -ErrorAction SilentlyContinue)) {
    Write-Host "Installing uv..." -ForegroundColor Yellow
    powershell -c "irm https://astral.sh/uv/install.ps1 | iex"
} else {
    Write-Host "uv is already installed." -ForegroundColor Green
}

# 8. Neovim
Install-WingetPackage "Neovim.Neovim" "Neovim" -Architecture $WINGET_ARCH

# 8.1 Configure a native ($WINGET_ARCH), allocator-compatible compiler for nvim-treesitter
$NVIM_CC_DIR = Join-Path $HOME ".local\bin"
$NVIM_CC = Join-Path $NVIM_CC_DIR "nvim-tree-sitter-cc.cmd"
$TREE_SITTER = (Get-Command tree-sitter.exe -ErrorAction Stop).Source
$TREE_SITTER_WRAPPER = Join-Path $NVIM_CC_DIR "tree-sitter.cmd"
New-Item -Path $NVIM_CC_DIR -ItemType Directory -Force | Out-Null
@"
@echo off
setlocal enabledelayedexpansion
set "args="
for %%a in (%*) do (
    set "arg=%%a"
    set "arg=!arg:x86_64-pc-windows-msvc=$ZIG_TARGET!"
    set "arg=!arg:aarch64-pc-windows-msvc=$ZIG_TARGET!"
    set "arg=!arg:i686-pc-windows-msvc=$ZIG_TARGET!"
    set "args=!args! !arg!"
)
zig cc -DTREE_SITTER_REUSE_ALLOCATOR !args!
"@ | Set-Content -Path $NVIM_CC -Encoding ascii
@"
@echo off
if /I `"%~1`"==`"build`" (
  `"$TREE_SITTER`" build --reuse-allocator %2 %3 %4 %5 %6 %7 %8 %9
) else (
  `"$TREE_SITTER`" %*
)
"@ | Set-Content -Path $TREE_SITTER_WRAPPER -Encoding ascii
[Environment]::SetEnvironmentVariable("CC", $NVIM_CC, "User")
$env:CC = $NVIM_CC
$env:Path = "$NVIM_CC_DIR;" + (($env:Path -split ";" | Where-Object {
    $_ -and $_ -ne (Join-Path $env:LOCALAPPDATA "nvim-data\mason\bin")
}) -join ";")

# 8.2 Install configured Treesitter parsers once, outside normal startup
nvim --headless +'lua require("nvim-treesitter").install({"javascript","typescript","tsx","c_sharp","python","markdown","markdown_inline"},{summary=true}):wait()' +'qa!'

# 8.3 Setup nvim as default for git
git config --global core.editor "nvim"

# 9. The Silver Searcher (ag)
Install-WingetPackage "hercules-ci.ag" "The Silver Searcher"

# 10. Docker Desktop
Install-WingetPackage "Docker.DockerDesktop" "Docker Desktop"

Write-Host "`nSetup complete! You may need to restart your terminal for all changes to take effect." -ForegroundColor Cyan
