# MCT EXAM MONITOR. Students start it from the exam's start screen: "Copy the monitor command", paste in PowerShell (not as
# administrator). The command sets $mct (backend address, exam, reg. no., this laptop's exam login) and runs this file.
# While the exam is open it reports to the exam backend, every minute and at once when it sees something:
#   - programs for remote help, screen sharing, meetings, robots/macros, AI apps and virtual machines (running or started)
#   - key presses and clicks sent by a program instead of a real keyboard/mouse (counts only: which key is never read)
#   - another window in front of the exam, the number of screens, Remote Desktop sessions
# It reads no files, no browsing history, nothing typed. It stops by itself when the exam is submitted, or when the window
# is closed. Nothing is installed. A copy of what it sent is kept in %TEMP%\mct_monitor.log on this laptop.
function Start-MctMonitor {
  if (-not $mct -or -not $mct.api) { Write-Host 'Start the monitor from the exam page: press "Copy the monitor command" there.' -ForegroundColor Yellow; return }
  $ErrorActionPreference = 'SilentlyContinue'
  try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
  $Host.UI.RawUI.WindowTitle = 'MCT exam monitor - keep this window open'
  $log = Join-Path $env:TEMP 'mct_monitor.log'
  function Note($t) { $l = (Get-Date -Format 'HH:mm:ss') + '  ' + $t; Add-Content -Path $log -Value $l; Write-Host $l }
  function Text($r) { if ($r -is [byte[]]) { [Text.Encoding]::UTF8.GetString($r) } else { [string]$r } }

  # window in front + screens
  try { Add-Type -AssemblyName System.Windows.Forms } catch {}
  if (-not ('MctWin' -as [type])) {
    try { Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class MctWin {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  public static string Front() { IntPtr h = GetForegroundWindow(); uint pid; GetWindowThreadProcessId(h, out pid); var s = new StringBuilder(200); GetWindowText(h, s, 200); return pid + "|" + s.ToString(); }
}
'@ } catch { }
  }
  # input check (separate file, so if a security program refuses it the rest still runs)
  $inputCheck = 'off'
  try {
    if (-not ('MctInput' -as [type])) { Add-Type -TypeDefinition (Text (Invoke-RestMethod -Uri ($mct.site + 'monitor_input.txt') -UseBasicParsing -TimeoutSec 30)) }
    [MctInput]::Start(); Start-Sleep -Milliseconds 800
    $inputCheck = if ([MctInput]::Running) { 'on' } else { 'off (Windows refused)' }
  } catch { $inputCheck = 'off (' + ($_.Exception.Message -replace '\s+', ' ').Substring(0, [Math]::Min(60, $_.Exception.Message.Length)) + ')' }

  # program names (lower case, without .exe) and what they are
  $watch = @{}
  'anydesk teamviewer teamviewer_service rustdesk ultraviewer ultraviewer_desktop uvnc_service parsecd remoting_host msra quickassist srservice strwinclt getscreen ammyy_admin supremo aeroadmin winvnc tvnserver vncserver vncviewer radmin rserver3 hoptodesk dwagent' -split ' ' | ForEach-Object { $watch[$_] = 'remote help' }
  'zoom ms-teams teams discord skype slack ciscocollabhost webexmeetings obs64 obs32 streamlabs whatsapp telegram googlemeet' -split ' ' | ForEach-Object { $watch[$_] = 'meeting / screen sharing' }
  'autohotkey autohotkey64 autohotkeyu64 autoit3 autoit3_x64 tinytask macrorecorder pulover jitbit python pythonw py' -split ' ' | ForEach-Object { $watch[$_] = 'robot / script' }
  'chatgpt claude copilot perplexity gemini' -split ' ' | ForEach-Object { $watch[$_] = 'AI app' }
  'vmtoolsd vboxservice vboxtray vmware virtualbox vmwaretray' -split ' ' | ForEach-Object { $watch[$_] = 'virtual machine' }
  $own = 'chrome msedge firefox brave opera vivaldi powershell powershell_ise pwsh conhost windowsterminal openconsole explorer shellexperiencehost searchhost searchapp startmenuexperiencehost lockapp textinputhost applicationframehost' -split ' '

  $alerts = New-Object System.Collections.ArrayList
  function Alert($t) { [void]$alerts.Add($t); Note ('ALERT ' + $t) }
  $seen = @{}; $lastFront = ''; $frontN = 0; $frontSaid = @{}; $screens = 0; $ki0 = 0; $mi0 = 0; $lastSend = [DateTime]::MinValue; $inj = 0; $fails = 0; $t0 = Get-Date

  try { $cs = Get-CimInstance Win32_ComputerSystem; if (($cs.Model + ' ' + $cs.Manufacturer) -match 'Virtual|VMware|VirtualBox|KVM|QEMU|Xen|Parallels') { Alert ('this exam runs inside a virtual machine (' + $cs.Model + ')') } } catch {}
  if ([System.Windows.Forms.SystemInformation]::TerminalServerSession -or $env:SESSIONNAME -match '^RDP') { Alert 'this laptop is being used through Remote Desktop' }

  Write-Host ''
  Write-Host '  MCT exam monitor is ON for' $mct.reg -ForegroundColor Green
  Write-Host '  Keep this window open (you may minimise it). It stops by itself when you submit.' -ForegroundColor Green
  Write-Host '  Input check:' $inputCheck
  Write-Host ''

  while ($true) {
    # programs
    $procs = @(Get-Process | Select-Object -ExpandProperty Name | ForEach-Object { $_.ToLower() } | Sort-Object -Unique)
    foreach ($p in $procs) { if ($watch.ContainsKey($p) -and -not $seen.ContainsKey($p)) { $seen[$p] = 1; Alert ($watch[$p] + ' program running: ' + $p) } }
    foreach ($p in @($seen.Keys)) { if ($procs -notcontains $p) { $seen.Remove($p); Note ('closed: ' + $p) } }
    # window in front (another program for 10 s or more)
    try { $f = [MctWin]::Front() -split '\|', 2; $fp = (Get-Process -Id ([int]$f[0])).Name.ToLower()
      if ($own -notcontains $fp) { if ($fp -eq $lastFront) { $frontN++ } else { $lastFront = $fp; $frontN = 1 }
        if ($frontN -eq 2 -and ((-not $frontSaid[$fp]) -or ((Get-Date) - $frontSaid[$fp]).TotalMinutes -ge 2)) { $frontSaid[$fp] = Get-Date; Alert ('window in front of the exam: ' + $fp + ' "' + ($f[1] -replace '\s+', ' ').Substring(0, [Math]::Min(50, $f[1].Length)) + '"') } }
      else { $lastFront = ''; $frontN = 0 } } catch {}
    # screens
    try { $n = [System.Windows.Forms.Screen]::AllScreens.Count; if ($n -ne $screens) { if ($n -gt 1) { Alert ([string]$n + ' screens connected') } elseif ($screens -gt 1) { Note 'back to one screen' }; $screens = $n } } catch {}
    # injected input since the last check
    $ki = 0; $mi = 0
    if ($inputCheck -eq 'on') { $ki = [MctInput]::KeysInjected; $mi = [MctInput]::ClicksInjected
      if ($ki -gt $ki0 -or $mi -gt $mi0) { $osk = if ($procs -contains 'osk') { ' (on-screen keyboard open)' } else { '' }
        $inj += ($ki - $ki0) + ($mi - $mi0); Alert ([string]($ki - $ki0) + ' keys + ' + ($mi - $mi0) + ' clicks sent by a program, not keyboard/mouse (robot or remote control)' + $osk); $ki0 = $ki; $mi0 = $mi } }

    # report: at once when there is something, else every minute
    if ($alerts.Count -gt 0 -and ((Get-Date) - $lastSend).TotalSeconds -ge 10 -or ((Get-Date) - $lastSend).TotalSeconds -ge 60) {
      $net = ''
      try { $c = Get-NetTCPConnection -State Established | Where-Object { $_.RemoteAddress -notmatch '^(127\.|::1)' } | Group-Object OwningProcess
        $names = @($c | ForEach-Object { (Get-Process -Id ([int]$_.Name)).Name.ToLower() } | Where-Object { $watch.ContainsKey($_) } | Sort-Object -Unique)
        if ($names.Count) { $net = ', online: ' + ($names -join ', ') } } catch {}
      $status = 'v1, input check ' + $inputCheck + ', screens ' + $screens + ', watched programs: ' + $(if ($seen.Count) { @($seen.Keys) -join ', ' } else { 'none' }) + $net
      $sent = @($alerts | Select-Object -First 5)
      $body = @{action = 'monitor'; xid = $mct.xid; reg = $mct.reg; device = $mct.device; token = $mct.token; status = $status; ki = $ki; mi = $mi; inj = $inj; alerts = $sent} | ConvertTo-Json -Compress
      try {
        $r = Invoke-RestMethod -Uri $mct.api -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'text/plain; charset=utf-8' -UseBasicParsing -TimeoutSec 30
        if ($r -is [string] -or $r -is [byte[]]) { $r = (Text $r) | ConvertFrom-Json }
        if ($r.ok) { $fails = 0; $lastSend = Get-Date; $inj = 0; $alerts.RemoveRange(0, $sent.Count); Note ('reported: ' + $status)
          if ($r.stop) { Note ($r.why + ' The monitor has stopped. You can close this window.'); break } }
        else { $fails++; Note ('the exam server refused: ' + $r.error); if ($r.code -eq 'LOGIN' -and $fails -ge 3) { Note 'Copy the monitor command again from the exam page.'; break } }
      } catch { $fails++; $lastSend = (Get-Date).AddSeconds(-45); Note ('no internet, will try again (' + $_.Exception.Message + ')') }
    }
    if (((Get-Date) - $t0).TotalHours -ge 6) { Note 'Stopped after 6 hours.'; break }
    Start-Sleep -Seconds 5
  }
}
Start-MctMonitor
