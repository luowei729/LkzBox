<#
.SYNOPSIS
  LkzBox Windows 桌面端管理员服务辅助脚本。
.DESCRIPTION
  放行 LkzBox 核心所需入站/本地规则并校验管理员权限，确保 WinTun 与 FlowTLS tcptls (WinDivert) 正常工作。
#>
param(
  [string]$CoreExe = "$PSScriptRoot\..\core-go\bin\lkzbox-core-windows-amd64.exe"
)

$ErrorActionPreference = "Stop"

$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
  Write-Error "请以管理员身份运行 PowerShell 执行本脚本。"
  exit 1
}

if (-not (Test-Path $CoreExe)) {
  Write-Error "未找到核心文件: $CoreExe"
  exit 1
}

$resolved = (Resolve-Path $CoreExe).Path
Write-Host "[LkzBox] 正在配置 Windows 防火墙放行规则: $resolved"
netsh advfirewall firewall delete rule name="LkzBox Core" 2>$null | Out-Null
netsh advfirewall firewall add rule name="LkzBox Core" dir=in action=allow program="$resolved" enable=yes profile=any | Out-Null
Write-Host "[LkzBox] 配置完成。使用 FlowTLS tcptls 模式时请以管理员权限启动 LkzBox。"
