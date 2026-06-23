# WSL Auto-Start Script for Windows Scheduled Task
# =================================================
# This script keeps WSL2 running after Windows boots.
# It creates a persistent background sleep process in WSL
# so systemd services (frpc, sshd, etc.) stay alive.
#
# Usage:
#   1. Save this script to C:\wsl-tunnel\wsl-auto-start.ps1
#   2. Create a Scheduled Task:
#      - Trigger: At system startup
#      - Action: Start program "powershell.exe"
#        Arguments: -ExecutionPolicy Bypass -File "C:\wsl-tunnel\wsl-auto-start.ps1"
#      - Principal: YOUR REAL USER ACCOUNT (not SYSTEM — WSL needs user context on Win11)
#      - Check "Run with highest privileges"
#      - Configure for: Windows 10/11

$WslDistro = "Ubuntu"
$LogFile = "C:\wsl-tunnel\wsl-startup.log"

# Log helper
Function Write-Log {
    Param([string]$msg)
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$ts | $msg" | Out-File -FilePath $LogFile -Append
}

Write-Log "========== WSL Auto-Start Begin =========="

# Check if WSL is installed
$wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue
if (-not $wsl) {
    Write-Log "ERROR: wsl.exe not found"
    exit 1
}

# Start WSL and keep it alive with a long-running sleep
try {
    $proc = Start-Process -FilePath "wsl.exe" -ArgumentList "-d $WslDistro -- sudo nohup sleep 999999" -WindowStyle Hidden -PassThru
    Write-Log "WSL keep-alive process started (PID: $($proc.Id))"
} catch {
    Write-Log "ERROR: Failed to start WSL: $_"
    exit 1
}

Write-Log "========== WSL Auto-Start End =========="
