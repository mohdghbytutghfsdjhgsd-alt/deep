param([switch]$TestAudio)
$ErrorActionPreference = 'Stop'

# Set to $false if you prefer MOHD's tab-reusing browser handler instead of instant launch.
$DirectYouTube = $true

# Forgiving thresholds tuned for real laptop/headset microphones and Indian English/Hinglish.
$WakeThreshold   = 0.50
$DirectThreshold = 0.55
$UnsureThreshold = 0.42
$CooldownSeconds = 0.55

# Diagnostic log so you can see exactly what Windows Speech heard.
$logDir = Join-Path $env:LOCALAPPDATA 'MOHD'
$logFile = Join-Path $logDir 'wake.log'
try { if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null } } catch {}
function Write-WakeLog([string]$msg) {
    try {
        $line = (Get-Date -Format 'HH:mm:ss.fff') + ' ' + $msg
        Add-Content -Path $logFile -Value $line -ErrorAction SilentlyContinue
    } catch {}
}

# Win32 hardware key injection (works globally even in background/fullscreen apps).
# Falls back to WScript.Shell SendKeys if Add-Type C# compilation is blocked.
$script:useWin32Keys = $false
$script:wshell = $null
try {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class MohdKeys {
    [DllImport("user32.dll")]
    public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
    public static void Tap(byte vk, int count) {
        for (int i = 0; i < count; i++) {
            keybd_event(vk, 0, 0, UIntPtr.Zero);
            keybd_event(vk, 0, 2, UIntPtr.Zero);
            if (i + 1 < count) System.Threading.Thread.Sleep(25);
        }
    }
}
'@ -ErrorAction Stop
    $script:useWin32Keys = $true
} catch {
    Write-WakeLog ('ADD_TYPE_FALLBACK ' + $_.Exception.Message)
    $script:wshell = New-Object -ComObject WScript.Shell
}

function Send-MediaKey([byte]$vk, [int]$count) {
    if ($script:useWin32Keys) {
        [MohdKeys]::Tap($vk, $count)
    } else {
        for ($i = 0; $i -lt $count; $i++) {
            $script:wshell.SendKeys([string][char]$vk)
            if ($i + 1 -lt $count) { Start-Sleep -Milliseconds 25 }
        }
    }
}

Add-Type -AssemblyName System.Speech

# Auto-pick en-IN first (best for Indian English / Hinglish), then en-US, then any English recognizer.
$installed = [System.Speech.Recognition.SpeechRecognitionEngine]::InstalledRecognizers()
$recInfo = $installed | Where-Object { $_.Culture.Name -eq 'en-IN' } | Select-Object -First 1
if (-not $recInfo) { $recInfo = $installed | Where-Object { $_.Culture.Name -eq 'en-US' } | Select-Object -First 1 }
if (-not $recInfo) { $recInfo = $installed | Where-Object { $_.Culture.TwoLetterISOLanguageName -eq 'en' } | Select-Object -First 1 }
if (-not $recInfo) { $recInfo = $installed | Select-Object -First 1 }
if (-not $recInfo) {
    [Console]::Error.WriteLine('No Windows Speech Recognition engine is installed. Install English (India) or English (US) Speech in Windows Settings.')
    exit 2
}

$engine = [System.Speech.Recognition.SpeechRecognitionEngine]::new($recInfo)
$culture = $engine.RecognizerInfo.Culture
$engine.BabbleTimeout = [TimeSpan]::FromSeconds(3)
$engine.EndSilenceTimeout = [TimeSpan]::FromMilliseconds(300)
$engine.EndSilenceTimeoutAmbiguous = [TimeSpan]::FromMilliseconds(500)

$spec = Get-Content -Raw (Join-Path $PSScriptRoot 'wake.json') | ConvertFrom-Json
$wakeSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($p in $spec.wake) {
    $c = $p.Trim().ToLowerInvariant()
    if ($c) { [void]$wakeSet.Add($c) }
}
foreach ($extra in @('please', 'can you', 'could you', 'bhai', 'zara')) {
    [void]$wakeSet.Add($extra)
}
[string[]]$wakePrefixes = [string[]]@($wakeSet | Sort-Object Length -Descending)

# Built-in command phrases from wake.json.
$mohdCanonical = @{}
$cmdSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($prop in $spec.commands.PSObject.Properties) {
    $canonList = @($prop.Value)
    if ($canonList.Count -eq 0) { continue }
    $canonPhrase = $canonList[0].Trim().ToLowerInvariant()
    foreach ($phrase in $canonList) {
        $clean = $phrase.Trim().ToLowerInvariant()
        if (-not $clean) { continue }
        $mohdCanonical[$clean] = $canonPhrase
        [void]$cmdSet.Add($clean)
    }
}

# Direct instant OS actions using Win32 keybd_event (zero AI lag, works globally in background/fullscreen).
$directActions = @{
    # Stop / Pause video (does NOT stop MOHD's mic!)
    'stop the video'          = 'media_toggle'
    'stop the youtube video'  = 'media_toggle'
    'stop youtube video'      = 'media_toggle'
    'pause the youtube video' = 'media_toggle'
    'pause youtube video'     = 'media_toggle'
    'play the youtube video'  = 'media_toggle'
    'play youtube video'      = 'media_toggle'
    'youtube video roko'      = 'media_toggle'
    'youtube video band karo' = 'media_toggle'
    'youtube video chalao'    = 'media_toggle'
    'stop video'              = 'media_toggle'
    'top the video'           = 'media_toggle'
    'pause the video'         = 'media_toggle'
    'pause video'             = 'media_toggle'
    'video stop'              = 'media_toggle'
    'video pause'             = 'media_toggle'
    'video roko'              = 'media_toggle'
    'video rok do'            = 'media_toggle'
    'video band karo'         = 'media_toggle'
    'stop playback'           = 'media_toggle'
    'hold the video'          = 'media_toggle'
    'freeze the video'        = 'media_toggle'
    'pause the music'         = 'media_toggle'
    'pause music'             = 'media_toggle'
    'stop the music'          = 'media_toggle'
    'stop music'              = 'media_toggle'
    'stop the song'           = 'media_toggle'
    'stop song'               = 'media_toggle'
    'pause the song'          = 'media_toggle'
    'pause song'              = 'media_toggle'
    'gaana roko'              = 'media_toggle'
    'rok do'                  = 'media_toggle'
    'roko'                    = 'media_toggle'
    # Play / Resume video or music
    'play the video'          = 'media_toggle'
    'play video'              = 'media_toggle'
    'resume the video'        = 'media_toggle'
    'resume video'            = 'media_toggle'
    'start the video'         = 'media_toggle'
    'start video'             = 'media_toggle'
    'continue the video'      = 'media_toggle'
    'video play'              = 'media_toggle'
    'video chalao'            = 'media_toggle'
    'video chalu karo'        = 'media_toggle'
    'play the music'          = 'media_toggle'
    'play music'              = 'media_toggle'
    'resume music'            = 'media_toggle'
    'play the song'           = 'media_toggle'
    'play song'               = 'media_toggle'
    'play pause'              = 'media_toggle'
    'gaana chalao'            = 'media_toggle'
    # Lower sound / volume down (-12% = 6 Win32 volume ticks)
    'lower the sound'         = 'vol_down_6'
    'lower sound'             = 'vol_down_6'
    'low the sound'           = 'vol_down_6'
    'lower the volume'        = 'vol_down_6'
    'lower volume'            = 'vol_down_6'
    'low volume'              = 'vol_down_6'
    'slow volume'             = 'vol_down_6'
    'turn down the sound'     = 'vol_down_6'
    'turn down sound'         = 'vol_down_6'
    'turn the sound down'     = 'vol_down_6'
    'turn down the volume'    = 'vol_down_6'
    'turn down volume'        = 'vol_down_6'
    'turn the volume down'    = 'vol_down_6'
    'volume down'             = 'vol_down_6'
    'sound down'              = 'vol_down_6'
    'reduce the sound'        = 'vol_down_6'
    'reduce sound'            = 'vol_down_6'
    'reduce the volume'       = 'vol_down_6'
    'reduce volume'           = 'vol_down_6'
    'decrease the sound'      = 'vol_down_6'
    'decrease sound'          = 'vol_down_6'
    'decrease the volume'     = 'vol_down_6'
    'decrease volume'         = 'vol_down_6'
    'make it quieter'         = 'vol_down_6'
    'make sound low'          = 'vol_down_6'
    'quieter'                 = 'vol_down_6'
    'softer'                  = 'vol_down_6'
    'awaaz kam karo'          = 'vol_down_6'
    'awaz kam karo'           = 'vol_down_6'
    'awaaz kam'               = 'vol_down_6'
    'awaz kam'                = 'vol_down_6'
    'sound kam karo'          = 'vol_down_6'
    'volume kam karo'         = 'vol_down_6'
    'awaaz dheere karo'       = 'vol_down_6'
    'dheere karo'             = 'vol_down_6'
    'kam karo'                = 'vol_down_6'
    # Small / Large volume down
    'lower the sound a little'  = 'vol_down_2'
    'lower the volume a little' = 'vol_down_2'
    'lower the volume a bit'    = 'vol_down_2'
    'volume down a little'      = 'vol_down_2'
    'sound down a little'       = 'vol_down_2'
    'volume thoda kam karo'     = 'vol_down_2'
    'thoda kam karo'            = 'vol_down_2'
    'lower the sound a lot'     = 'vol_down_12'
    'lower the volume a lot'    = 'vol_down_12'
    'volume down a lot'         = 'vol_down_12'
    # Raise sound / volume up (+12% = 6 Win32 volume ticks)
    'raise the sound'         = 'vol_up_6'
    'raise sound'             = 'vol_up_6'
    'raise the volume'        = 'vol_up_6'
    'raise volume'            = 'vol_up_6'
    'high volume'             = 'vol_up_6'
    'turn up the sound'       = 'vol_up_6'
    'turn up sound'           = 'vol_up_6'
    'turn the sound up'       = 'vol_up_6'
    'turn up the volume'      = 'vol_up_6'
    'turn up volume'          = 'vol_up_6'
    'turn the volume up'      = 'vol_up_6'
    'volume up'               = 'vol_up_6'
    'sound up'                = 'vol_up_6'
    'increase the sound'      = 'vol_up_6'
    'increase sound'          = 'vol_up_6'
    'increase the volume'     = 'vol_up_6'
    'increase volume'         = 'vol_up_6'
    'make it louder'          = 'vol_up_6'
    'louder'                  = 'vol_up_6'
    'awaaz badhao'            = 'vol_up_6'
    'awaz badhao'             = 'vol_up_6'
    'awaaz badha do'          = 'vol_up_6'
    'awaz badha do'           = 'vol_up_6'
    'sound badhao'            = 'vol_up_6'
    'volume badhao'           = 'vol_up_6'
    'volume zyada karo'       = 'vol_up_6'
    'awaaz zyada karo'        = 'vol_up_6'
    'full volume'             = 'vol_up_25'
    # Small / Large volume up
    'raise the sound a little'  = 'vol_up_2'
    'raise the volume a little' = 'vol_up_2'
    'raise the volume a bit'    = 'vol_up_2'
    'volume up a little'        = 'vol_up_2'
    'sound up a little'         = 'vol_up_2'
    'volume thoda badhao'       = 'vol_up_2'
    'thoda badhao'              = 'vol_up_2'
    'raise the sound a lot'     = 'vol_up_12'
    'raise the volume a lot'    = 'vol_up_12'
    'volume up a lot'           = 'vol_up_12'
    # Mute / Unmute toggle
    'mute'                    = 'vol_mute'
    'mute the sound'          = 'vol_mute'
    'mute sound'              = 'vol_mute'
    'mute the volume'         = 'vol_mute'
    'mute volume'             = 'vol_mute'
    'silence'                 = 'vol_mute'
    'sound off'               = 'vol_mute'
    'volume off'              = 'vol_mute'
    'awaaz band karo'         = 'vol_mute'
    'awaz band karo'          = 'vol_mute'
    'unmute'                  = 'vol_mute'
    'unmute the sound'        = 'vol_mute'
    'unmute sound'            = 'vol_mute'
    'unmute the volume'       = 'vol_mute'
    'unmute volume'           = 'vol_mute'
    'sound on'                = 'vol_mute'
    'volume on'               = 'vol_mute'
    'awaaz chalu karo'        = 'vol_mute'
    'toggle mute'             = 'vol_mute'
    # Next / Previous track
    'next video'              = 'media_next'
    'next track'              = 'media_next'
    'next song'               = 'media_next'
    'skip video'              = 'media_next'
    'skip song'               = 'media_next'
    'agla gaana'              = 'media_next'
    'agla video'              = 'media_next'
    'previous video'          = 'media_prev'
    'previous track'          = 'media_prev'
    'previous song'           = 'media_prev'
    'last song'               = 'media_prev'
    'pichla gaana'            = 'media_prev'
}

if ($DirectYouTube) {
    foreach ($ytPhrase in @(
        'open youtube', 'open you tube', 'please open youtube', 'can you open youtube',
        'launch youtube', 'start youtube', 'go to youtube',
        'youtube kholo', 'youtube khol do', 'youtube open karo'
    )) {
        $directActions[$ytPhrase] = 'open_youtube'
    }
}

foreach ($k in $directActions.Keys) { [void]$cmdSet.Add($k) }

$allCmds = [string[]]::new($cmdSet.Count)
$cmdSet.CopyTo($allCmds)

# Build compact SRGS grammars: (1) bare wake phrase, (2) optional prefix + command.
$wakeChoices = [System.Speech.Recognition.Choices]::new([string[]]$wakePrefixes)
$cmdChoices  = [System.Speech.Recognition.Choices]::new([string[]]$allCmds)

$gbWake = [System.Speech.Recognition.GrammarBuilder]::new()
$gbWake.Culture = $culture
$gbWake.Append($wakeChoices)
$gWake = [System.Speech.Recognition.Grammar]::new($gbWake)
$gWake.Name = 'wake'

$gbCmd = [System.Speech.Recognition.GrammarBuilder]::new()
$gbCmd.Culture = $culture
$gbCmd.Append($cmdChoices)
$gCmd = [System.Speech.Recognition.Grammar]::new($gbCmd)
$gCmd.Name = 'cmd'

$gbPrefixed = [System.Speech.Recognition.GrammarBuilder]::new()
$gbPrefixed.Culture = $culture
$gbPrefixed.Append($wakeChoices)
$gbPrefixed.Append($cmdChoices)
$gPrefixed = [System.Speech.Recognition.Grammar]::new($gbPrefixed)
$gPrefixed.Name = 'prefixed'

$engine.LoadGrammar($gWake)
$engine.LoadGrammar($gCmd)
$engine.LoadGrammar($gPrefixed)

$lastAction = ''
$lastActionTime = [DateTime]::MinValue

function Strip-WakePrefix([string]$text) {
    $lower = $text.Trim().ToLowerInvariant()
    foreach ($prefix in $wakePrefixes) {
        if ($lower -eq $prefix) { return @{ HasPrefix = $true; Prefix = $prefix; Body = '' } }
        if ($lower.StartsWith("$prefix ")) {
            return @{ HasPrefix = $true; Prefix = $prefix; Body = $lower.Substring($prefix.Length).Trim() }
        }
    }
    return @{ HasPrefix = $false; Prefix = ''; Body = $lower }
}

function Invoke-DirectAction([string]$action) {
    switch ($action) {
        'vol_down_2'   { Send-MediaKey 0xAE 2;  return 'Volume down slightly' }
        'vol_down_6'   { Send-MediaKey 0xAE 6;  return 'Sound lowered' }
        'vol_down_12'  { Send-MediaKey 0xAE 12; return 'Volume lowered a lot' }
        'vol_up_2'     { Send-MediaKey 0xAF 2;  return 'Volume up slightly' }
        'vol_up_6'     { Send-MediaKey 0xAF 6;  return 'Sound raised' }
        'vol_up_12'    { Send-MediaKey 0xAF 12; return 'Volume raised a lot' }
        'vol_up_25'    { Send-MediaKey 0xAF 25; return 'Full volume' }
        'vol_mute'     { Send-MediaKey 0xAD 1;  return 'Mute toggled' }
        'media_toggle' { Send-MediaKey 0xB3 1;  return 'Video stopped / toggled' }
        'media_next'   { Send-MediaKey 0xB0 1;  return 'Next video / track' }
        'media_prev'   { Send-MediaKey 0xB1 1;  return 'Previous video / track' }
        'open_youtube' { Start-Process 'https://www.youtube.com' | Out-Null; return 'Opening YouTube' }
    }
    return ''
}

try {
    if ($TestAudio) {
        Write-Output "Recognizer: $($recInfo.Name) [$($culture.Name)]"
        $voice = [System.Speech.Synthesis.SpeechSynthesizer]::new()
        foreach ($text in 'hey mohd', 'stop the youtube video', 'stop the video', 'lower the sound', 'raise the volume', 'mute', 'open youtube') {
            $stream = [IO.MemoryStream]::new()
            $voice.SetOutputToWaveStream($stream)
            $voice.Speak($text)
            $voice.SetOutputToNull()
            $stream.Position = 0
            $engine.SetInputToWaveStream($stream)
            $r = $engine.Recognize()
            if ($r) {
                Write-Output "$text => $($r.Text) ($($r.Confidence.ToString('0.00')))"
            } else {
                Write-Output "$text => (no match)"
            }
            $engine.SetInputToNull()
            $stream.Dispose()
        }
        $voice.Dispose()
        exit
    }

    try {
        $engine.SetInputToDefaultAudioDevice()
    } catch {
        Write-WakeLog ('MIC_ERROR ' + $_.Exception.Message)
        [Console]::Error.WriteLine('Microphone unavailable: ' + $_.Exception.Message)
        exit 3
    }

    Write-WakeLog "READY culture=$($culture.Name) recognizer=$($recInfo.Name)"
    [Console]::WriteLine('READY')

    while ($true) {
        $r = $engine.Recognize([TimeSpan]::FromSeconds(30))
        if ($null -eq $r) { continue }

        $parsed = Strip-WakePrefix $r.Text
        $needed = if ($parsed.HasPrefix -or $parsed.Body -eq 'stop') { $WakeThreshold } else { $DirectThreshold }
        Write-WakeLog "HEARD_RAW='$($r.Text)' conf=$($r.Confidence.ToString('0.00')) body='$($parsed.Body)' need=$needed"

        if ($r.Confidence -ge $needed) {
            if ($parsed.Body -and $directActions.ContainsKey($parsed.Body)) {
                $act = $directActions[$parsed.Body]
                $now = [DateTime]::UtcNow
                if ($act -ne $lastAction -or ($now - $lastActionTime).TotalSeconds -ge $CooldownSeconds) {
                    $lastAction = $act
                    $lastActionTime = $now
                    $label = Invoke-DirectAction $act
                    Write-WakeLog "EXEC direct=$act label=$label"
                    if ($label) { [Console]::WriteLine("INFO $label") }
                }
                continue
            }

            if ($parsed.Body -and $mohdCanonical.ContainsKey($parsed.Body)) {
                $canon = $mohdCanonical[$parsed.Body]
                if ($parsed.HasPrefix) {
                    [Console]::WriteLine("HEARD $($parsed.Prefix) $canon")
                } else {
                    [Console]::WriteLine("HEARD $canon")
                }
                continue
            }

            [Console]::WriteLine("HEARD $($r.Text)")
        } elseif ($r.Confidence -ge $UnsureThreshold) {
            [Console]::WriteLine("UNSURE $($r.Text)")
        }
    }
} catch {
    Write-WakeLog ('FATAL ' + $_.Exception.Message)
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} finally {
    $engine.Dispose()
}
