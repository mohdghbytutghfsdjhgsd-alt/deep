param([switch]$Speak)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName System.Speech
if ($Speak) {
    $speaker = [System.Speech.Synthesis.SpeechSynthesizer]::new()
    try { $speaker.Speak([Console]::ReadLine()) } finally { $speaker.Dispose() }
    exit
}
$installed = [System.Speech.Recognition.SpeechRecognitionEngine]::InstalledRecognizers()
$recInfo = $installed | Where-Object { $_.Culture.Name -eq 'en-IN' } | Select-Object -First 1
if (-not $recInfo) { $recInfo = $installed | Where-Object { $_.Culture.Name -eq 'en-US' } | Select-Object -First 1 }
if (-not $recInfo) { $recInfo = $installed | Where-Object { $_.Culture.TwoLetterISOLanguageName -eq 'en' } | Select-Object -First 1 }
if (-not $recInfo) { $recInfo = $installed | Select-Object -First 1 }
if (-not $recInfo) { throw 'No Windows Speech Recognition engine is installed.' }

$engine = [System.Speech.Recognition.SpeechRecognitionEngine]::new($recInfo)
$engine.BabbleTimeout = [TimeSpan]::FromSeconds(4)
$engine.EndSilenceTimeout = [TimeSpan]::FromMilliseconds(650)
try {
    $engine.LoadGrammar([System.Speech.Recognition.DictationGrammar]::new())
    $engine.SetInputToDefaultAudioDevice()
    [Console]::WriteLine('READY')
    while ($true) {
        $r = $engine.Recognize([TimeSpan]::FromSeconds(15))
        if ($null -ne $r -and $r.Confidence -ge 0.42) {
            [Console]::WriteLine('TEXT ' + $r.Text)
        }
    }
} finally { $engine.Dispose() }
