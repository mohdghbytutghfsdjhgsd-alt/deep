param([switch]$TestAudio)
$ErrorActionPreference = 'Stop'

# Set to $false if you prefer Deep/Jiwa itself to manage YouTube tabs instead of opening immediately.
$DirectYouTube = $true

# Confidence thresholds (stock Jiwa uses 0.85 for HEARD and 0.76 for UNSURE).
$WakeThreshold   = 0.66
$DirectThreshold = 0.72
$UnsureThreshold = 0.56

# Prevent accidental duplicate triggers inside this cooldown window (seconds).
$CooldownSeconds = 0.8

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

# Snappy end-of-speech timings so commands fire fast and evenly.
$engine.BabbleTimeout = [TimeSpan]::FromSeconds(3)
$engine.EndSilenceTimeout = [TimeSpan]::FromMilliseconds(400)
$engine.EndSilenceTimeoutAmbiguous = [TimeSpan]::FromMilliseconds(550)

$spec = Get-Content -Raw (Join-Path $PSScriptRoot 'wake.json') | ConvertFrom-Json

$phraseSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$wakeList = [System.Collections.Generic.List[string]]::new()
foreach ($prefix in $spec.wake) {
    $clean = $prefix.Trim().ToLowerInvariant()
    if ($clean) {
        $wakeList.Add($clean)
        [void]$phraseSet.Add($clean)
    }
}
$wakePrefixes = @($wakeList | Sort-Object Length -Descending)

# Built-in command phrases from wake.json.
$jiwaCanonical = @{}
foreach ($prop in $spec.commands.PSObject.Properties) {
    $canonList = @($prop.Value)
    if ($canonList.Count -eq 0) { continue }
    $canonPhrase = $canonList[0].Trim().ToLowerInvariant()
    foreach ($phrase in $canonList) {
        $clean = $phrase.Trim().ToLowerInvariant()
        if (-not $clean) { continue }
        $jiwaCanonical[$clean] = $canonPhrase
        [void]$phraseSet.Add($clean)
        foreach ($prefix in $wakePrefixes) {
            [void]$phraseSet.Add("$prefix $clean")
        }
    }
}

# Instant local actions executed directly inside wake.ps1 (<100 ms, no AI key or wake wait needed).
$directActions = @{
    # Volume down (-10%)
    'lower the volume'       = 'vol_down_5'
    'lower volume'           = 'vol_down_5'
    'volume down'            = 'vol_down_5'
    'turn down the volume'   = 'vol_down_5'
    'turn volume down'       = 'vol_down_5'
    'decrease volume'        = 'vol_down_5'
    'decrease the volume'    = 'vol_down_5'
    'reduce volume'          = 'vol_down_5'
    'reduce the volume'      = 'vol_down_5'
    'make it quieter'        = 'vol_down_5'
    'awaaz kam karo'         = 'vol_down_5'
    'awaz kam karo'          = 'vol_down_5'
    'volume kam karo'        = 'vol_down_5'
    'sound kam karo'         = 'vol_down_5'
    # Volume down small (-4%)
    'volume down a little'   = 'vol_down_2'
    'lower volume a little'  = 'vol_down_2'
    'lower the volume a bit' = 'vol_down_2'
    'volume thoda kam karo'  = 'vol_down_2'
    'thoda kam karo'         = 'vol_down_2'
    # Volume down big (-20%)
    'volume down a lot'      = 'vol_down_10'
    'lower volume a lot'     = 'vol_down_10'
    # Volume up (+10%)
    'raise the volume'       = 'vol_up_5'
    'raise volume'           = 'vol_up_5'
    'volume up'              = 'vol_up_5'
    'turn up the volume'     = 'vol_up_5'
    'turn volume up'         = 'vol_up_5'
    'increase volume'        = 'vol_up_5'
    'increase the volume'    = 'vol_up_5'
    'make it louder'         = 'vol_up_5'
    'awaaz badhao'           = 'vol_up_5'
    'awaz badhao'            = 'vol_up_5'
    'volume badhao'          = 'vol_up_5'
    'sound badhao'           = 'vol_up_5'
    # Volume up small (+4%)
    'volume up a little'     = 'vol_up_2'
    'raise volume a little'  = 'vol_up_2'
    'raise the volume a bit' = 'vol_up_2'
    'volume thoda badhao'    = 'vol_up_2'
    'thoda badhao'           = 'vol_up_2'
    # Volume up big (+20%)
    'volume up a lot'        = 'vol_up_10'
    'raise volume a lot'     = 'vol_up_10'
    # Mute toggle
    'mute'                   = 'vol_mute'
    'mute volume'            = 'vol_mute'
    'mute the volume'        = 'vol_mute'
    'mute sound'             = 'vol_mute'
    'unmute'                 = 'vol_mute'
    'unmute volume'          = 'vol_mute'
    'unmute the volume'      = 'vol_mute'
    'toggle mute'            = 'vol_mute'
    'awaaz band karo'        = 'vol_mute'
    'awaz band karo'         = 'vol_mute'
    # Media controls (multi-word phrases to avoid false triggers)
    'pause video'            = 'media_toggle'
    'pause music'            = 'media_toggle'
    'play video'             = 'media_toggle'
    'play music'             = 'media_toggle'
    'resume video'           = 'media_toggle'
    'resume music'           = 'media_toggle'
    'play pause'             = 'media_toggle'
    'video roko'             = 'media_toggle'
    'video chalao'           = 'media_toggle'
    'next track'             = 'media_next'
    'next song'              = 'media_next'
    'next video'             = 'media_next'
    'agla gaana'             = 'media_next'
    'previous track'         = 'media_prev'
    'previous song'          = 'media_prev'
    'pichla gaana'           = 'media_prev'
}

if ($DirectYouTube) {
    foreach ($ytPhrase in @(
        'open youtube', 'please open youtube', 'can you open youtube',
        'launch youtube', 'start youtube', 'youtube kholo', 'youtube khol do',
        'youtube open karo'
    )) {
        $directActions[$ytPhrase] = 'open_youtube'
    }
}

foreach ($phrase in $directActions.Keys) {
    [void]$phraseSet.Add($phrase)
    foreach ($prefix in $wakePrefixes) {
        [void]$phraseSet.Add("$prefix $phrase")
    }
}

$phrases = [string[]]::new($phraseSet.Count)
$phraseSet.CopyTo($phrases)

$grammar = [System.Speech.Recognition.GrammarBuilder]::new()
$grammar.Culture = $culture
$grammar.Append([System.Speech.Recognition.Choices]::new($phrases))
$engine.LoadGrammar([System.Speech.Recognition.Grammar]::new($grammar))

$wshell = New-Object -ComObject WScript.Shell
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
        'vol_down_2'   { 1..2  | ForEach-Object { $wshell.SendKeys([string][char]174) }; return 'Volume down slightly' }
        'vol_down_5'   { 1..5  | ForEach-Object { $wshell.SendKeys([string][char]174) }; return 'Volume down' }
        'vol_down_10'  { 1..10 | ForEach-Object { $wshell.SendKeys([string][char]174) }; return 'Volume lowered' }
        'vol_up_2'     { 1..2  | ForEach-Object { $wshell.SendKeys([string][char]175) }; return 'Volume up slightly' }
        'vol_up_5'     { 1..5  | ForEach-Object { $wshell.SendKeys([string][char]175) }; return 'Volume up' }
        'vol_up_10'    { 1..10 | ForEach-Object { $wshell.SendKeys([string][char]175) }; return 'Volume raised' }
        'vol_mute'     { $wshell.SendKeys([string][char]173); return 'Mute toggled' }
        'media_toggle' { $wshell.SendKeys([string][char]179); return 'Play / Pause' }
        'media_next'   { $wshell.SendKeys([string][char]176); return 'Next track' }
        'media_prev'   { $wshell.SendKeys([string][char]177); return 'Previous track' }
        'open_youtube' { Start-Process 'https://www.youtube.com' | Out-Null; return 'Opening YouTube' }
    }
    return ''
}

try {
    if ($TestAudio) {
        Write-Output "Recognizer: $($recInfo.Name) [$($culture.Name)]"
        $voice = [System.Speech.Synthesis.SpeechSynthesizer]::new()
        foreach ($text in 'hey deep', 'open youtube', 'lower the volume', 'raise the volume', 'mute', 'stop') {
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
        [Console]::Error.WriteLine('Microphone unavailable: ' + $_.Exception.Message)
        exit 3
    }

    [Console]::WriteLine('READY')

    while ($true) {
        $r = $engine.Recognize([TimeSpan]::FromSeconds(30))
        if ($null -eq $r) { continue }

        $parsed = Strip-WakePrefix $r.Text
        $needed = if ($parsed.HasPrefix -or $parsed.Body -eq 'stop') { $WakeThreshold } else { $DirectThreshold }

        if ($r.Confidence -ge $needed) {
            if ($parsed.Body -and $directActions.ContainsKey($parsed.Body)) {
                $act = $directActions[$parsed.Body]
                $now = [DateTime]::UtcNow
                if ($act -ne $lastAction -or ($now - $lastActionTime).TotalSeconds -ge $CooldownSeconds) {
                    $lastAction = $act
                    $lastActionTime = $now
                    $label = Invoke-DirectAction $act
                    if ($label) { [Console]::WriteLine("INFO $label") }
                }
                continue
            }

            if ($parsed.Body -and $jiwaCanonical.ContainsKey($parsed.Body)) {
                $canon = $jiwaCanonical[$parsed.Body]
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
} finally {
    $engine.Dispose()
}
