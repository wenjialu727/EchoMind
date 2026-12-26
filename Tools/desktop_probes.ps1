# Local test material only. No personal text, credentials or paid services.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build/probes'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$wave = Join-Path $out 'flight.wav'
$reading = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'narration.txt') -Raw -Encoding UTF8
Add-Type -AssemblyName System.Speech
$speaker = [System.Speech.Synthesis.SpeechSynthesizer]::new()
try {
    $voice = $speaker.GetInstalledVoices() | Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.Name -like 'en-*' } | Select-Object -First 1
    if (-not $voice) { throw 'No English voice' }
    $speaker.SelectVoice($voice.VoiceInfo.Name)
    $speaker.Rate = -2
    $speaker.SetOutputToWaveFile($wave)
    $speaker.Speak($reading)
} finally { $speaker.Dispose() }
$duration = ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 $wave
if ($LASTEXITCODE -ne 0 -or [double]$duration -lt 10) { throw 'Invalid narration' }
$clip = Join-Path $out 'seek.wav'
ffmpeg -nostdin -hide_banner -loglevel error -ss 5.0 -i $wave -t 3 -ar 16000 -ac 1 -y $clip
if ($LASTEXITCODE -ne 0) { throw 'Cannot decode speech' }
$stats = python -c "import wave,sys,array,json; f=wave.open(sys.argv[1]); pcm=array.array('h',f.readframes(f.getnframes())); peak=max(map(abs,pcm)); assert f.getnframes()==48000 and peak>100; print(json.dumps({'frames':len(pcm),'peak16':peak}))" $clip
if ($LASTEXITCODE -ne 0) { throw 'Clip verification failed' }
$report = [ordered]@{voice=$voice.VoiceInfo.Name; duration=[double]$duration; seek=5; clip=$stats | ConvertFrom-Json}
$net = curl.exe -q --fail --silent --show-error --max-time 15 --retry 1 https://api.dictionaryapi.dev/api/v2/entries/en/apple
if ($LASTEXITCODE -eq 0) {
    $word = @($net | ConvertFrom-Json)[0]
    if ($word.word -ne 'apple' -or $word.meanings.Count -lt 1) { throw 'Unexpected dictionary response' }
    $report.transport = @{word=$word.word; groups=$word.meanings.Count; endpoint='api.dictionaryapi.dev'; passed=$true}
} else { $report.transport = @{passed=$false} }
$report | ConvertTo-Json -Depth 4 | Tee-Object -FilePath (Join-Path $out 'desktop.json')
