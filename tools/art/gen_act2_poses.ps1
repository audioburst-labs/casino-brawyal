# Attack pose frames for the Act II enemies (patch 1.34). The node generator needs
# node, which the dev machine lacks, so this is a PowerShell port of its image
# EDIT branch: each frame edits the enemy's idle sprite so the character stays
# identical across windup / strike / follow. Keys come from the untracked `env`.
#   powershell -ExecutionPolicy Bypass -File tools/art/gen_act2_poses.ps1 [-Only id,id] [-Force]
# Frames land as assets/characters/<id>_punch_<windup|strike|follow>.png and are
# chroma-keyed at the end (tools/art/chroma_key.gd). Do NOT colour-grade them.
param([string[]]$Only, [switch]$Force)
$ErrorActionPreference = "Stop"
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$cfg = @{}
foreach ($line in Get-Content "$root\env") {
  if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') { $cfg[$matches[1]] = $matches[2].Trim('"', "'") }
}
$manifest = Get-Content "$root\tools\art\art_manifest.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$url = $cfg['AZURE_OPENAI_IMAGE_ENDPOINT'].TrimEnd('/') + "/openai/v1/images/edits"
$magenta = "The entire background must be one flat, uniform, pure magenta color (#FF00FF) filling every pixel that is not the subject. No gradients, no vignette, no shadows cast on the background, no magenta anywhere on the subject itself."

# id -> windup, strike, follow
$poses = [ordered]@{
  dedicated_employee = @(
    "a DESPERATE WIND-UP: one fist raised far back behind the shoulder clutching crumpled papers, teeth gritted, body coiled and leaning back",
    "the IMPACT INSTANT of an overworked flailing punch: fist and papers flung forward and slightly left, whole body lunging after it, papers flying, a motion blur trailing the arm",
    "a WINDED FOLLOW-THROUGH: arm hanging low and forward after the swing, hunched and panting, a few sheets of paper fluttering down")
  aggressive_workstation = @(
    "a RAGING WIND-UP: rearing back with both keyboard-arms raised high, the screen face glaring angrily, body tilted backwards",
    "the IMPACT INSTANT of a keyboard smash: both arms slammed forward and slightly left, keycaps and sparks flying, the screen flashing, a motion blur trailing the arms",
    "a SMOKING FOLLOW-THROUGH: arms hanging low and forward after the smash, the screen flickering, wisps of smoke and a few loose keycaps")
  prototype = @(
    "a CHARGING WIND-UP: the weapon arm pulled far back and glowing with building energy, body crouched and coiled",
    "the IMPACT INSTANT of a lunging strike: arm thrust forward and slightly left in a burst of bright sparks, body stretched out after it, a motion blur trailing the arm",
    "a VENTING FOLLOW-THROUGH: arm extended low and forward, steam hissing from its joints, body settling back")
  deranged_artist = @(
    "a MANIC WIND-UP: a dripping paintbrush raised high overhead in one hand, wild eyes, body arched back, paint dripping onto the shoulder",
    "the IMPACT INSTANT of a wild slash: the brush swung down and forward to the left flinging a spray of paint, body lunging after it, a motion blur trailing the arm",
    "a SPLATTERED FOLLOW-THROUGH: the brush swept low past the knee, paint splattered across the clothes, a manic grin")
  unpaid_intern = @(
    "a NERVOUS WIND-UP: arm cocked far back holding a steaming coffee cup, shoulders hunched, eyes squeezed half shut",
    "the IMPACT INSTANT of a panicked throw: arm flung forward and slightly left, the coffee cup leaving the hand in a splash, body stumbling forward, a motion blur trailing the arm",
    "an APOLOGETIC FOLLOW-THROUGH: hand still extended forward after the throw, a sheepish wince, weight lurching onto the front foot")
  compliance_auditor = @(
    "a STERN WIND-UP: a big rubber stamp raised high overhead in one hand, the other holding a thick binder, cold glare, body leaning back",
    "the IMPACT INSTANT of a stamping blow: the stamp slammed forward and slightly left in a burst of red ink, body lunging after it, a motion blur trailing the arm",
    "a COMPOSED FOLLOW-THROUGH: the stamp pressed forward at arm's length, torso leaning in, red ink splatter in the air")
  team_manager = @(
    "a SCOLDING WIND-UP: one arm cocked back with a clipboard raised high, the other hand's finger pulled back ready to jab, glaring",
    "the IMPACT INSTANT of a jab: the clipboard swung forward and slightly left and a finger stabbing out, body lunging after it, a motion blur trailing the arm",
    "a LECTURING FOLLOW-THROUGH: arm extended forward with a wagging finger, leaning in, clipboard lowered")
  temp = @(
    "a CLUMSY WIND-UP: a file folder held far back over the shoulder ready to throw, tongue out in concentration, knees bent",
    "the IMPACT INSTANT of a throw: the folder flung forward and slightly left with papers bursting out of it, body stumbling after it, a motion blur trailing the arm",
    "a SHEEPISH FOLLOW-THROUGH: arm hanging forward after the throw, empty hand open, a wince, a few papers drifting down")
  hr_director = @(
    "a COLD WIND-UP: a thick folder of pink slips raised high overhead in both hands like a gavel, expressionless glare, body leaning back",
    "the IMPACT INSTANT of a gavel-like slam: the folder brought down forward and slightly left, pink slips bursting out of it, body lunging after it, a motion blur trailing the arms",
    "a COMPOSED FOLLOW-THROUGH: the folder lowered and held forward, pink slips fluttering down, perfectly poised")
  project_manager = @(
    "a DEADLINE WIND-UP: a rolled-up project chart held like a club far back over the shoulder, sticky notes stuck to the suit, a grim look",
    "the IMPACT INSTANT of a club swing: the rolled chart swung forward and slightly left, sticky notes flying off, body lunging after it, a motion blur trailing the arm",
    "an OVERCOMMITTED FOLLOW-THROUGH: the chart swept low and forward, sticky notes raining down, body hunched")
  head_of_monetization = @(
    "a SMUG WIND-UP: a fan of credit cards and banknotes held like throwing blades far back behind the shoulder, a greedy grin, body leaning back",
    "the IMPACT INSTANT of a flung spray: cards and banknotes thrown forward and slightly left in a big fan, body lunging after it, a motion blur trailing the arm",
    "a GLOATING FOLLOW-THROUGH: arm extended forward and empty, banknotes fluttering through the air, a smug grin")
  # The CEO has two forms that swap on his phase change, so each gets its own set.
  # Phase 2 frames are named the_ceo_phase1_* (UnitView.show_phase reloads them).
  the_ceo = @(
    "a CALM WIND-UP: the golf club lifted back over the shoulder in one hand, the other tucking the glowing tablet under his arm, a cold smile, coat swirling",
    "the IMPACT INSTANT of a golf swing: the gold club swept forward and slightly left in a bright arc, coat flaring out behind him, body lunging after it, a motion blur trailing the club",
    "a POISED FOLLOW-THROUGH: the club extended forward and low after the swing, the coat settling, a satisfied smirk")
  the_ceo_phase1 = @(
    "a FURIOUS WIND-UP: the golf club hauled far back over the shoulder in a white-knuckled grip, red eyes blazing, body coiled and leaning back, tie whipping",
    "the IMPACT INSTANT of a savage swing: the gold club smashed forward and slightly left in a bright arc with sparks, body lunging after it, a motion blur trailing the club",
    "a SEETHING FOLLOW-THROUGH: the club swept low and forward, chest heaving, red eyes glaring, loose papers flying")
}
$bases = @{ the_ceo = "boss_the_ceo.png"; the_ceo_phase1 = "boss_the_ceo_phase1.png" }
$names = @("windup", "strike", "follow")
$todo = @()
foreach ($id in $poses.Keys) {
  if ($Only -and ($Only -notcontains $id)) { continue }
  for ($i = 0; $i -lt 3; $i++) {
    $out = "$root\assets\characters\${id}_punch_$($names[$i]).png"
    if ((Test-Path $out) -and -not $Force) { continue }
    $todo += [pscustomobject]@{ id = $id; frame = $names[$i]; text = $poses[$id][$i]; out = $out }
  }
}
"$($todo.Count) frames to make"
$keyed = @()
foreach ($t in $todo) {
  $baseFile = if ($bases.ContainsKey($t.id)) { $bases[$t.id] } else { "enemy_$($t.id).png" }
  $base = "$root\assets\characters\$baseFile"
  $prompt = $manifest.style_prefix + "`n`nRedraw this exact same character, with the same design, outfit, colours, face and identical art style, in " + $t.text + ". Full body, three-quarter view, facing slightly left toward their target. Same scale and framing as the original.`n`n" + $magenta
  $tmp = Join-Path $env:TEMP "pose_$($t.id)_$($t.frame).json"
  for ($try = 0; $try -lt 5; $try++) {
    & curl.exe -s -S -X POST $url -H "api-key: $($cfg['AZURE_OPENAI_IMAGE_API_KEY'])" `
      -F "model=$($cfg['AZURE_OPENAI_IMAGE_DEPLOYMENT'])" --form-string "prompt=$prompt" `
      -F "size=1024x1536" -F "quality=high" -F "image=@$base;type=image/png" -o $tmp --max-time 300
    $json = $null
    try { $json = Get-Content $tmp -Raw | ConvertFrom-Json } catch {}
    if ($json -and $json.data) {
      [IO.File]::WriteAllBytes($t.out, [Convert]::FromBase64String($json.data[0].b64_json))
      "saved $($t.id) $($t.frame)"
      $keyed += $t.out
      break
    }
    "retry $($t.id) $($t.frame)"
    Start-Sleep -Seconds 25
  }
  Remove-Item $tmp -ErrorAction SilentlyContinue
}
if ($keyed.Count -gt 0) {
  $godot = "$root\tools\godot\Godot_v4.5.2-stable_win64_console.exe"
  & $godot --headless --path $root -s res://tools/art/chroma_key.gd -- @keyed
}
"done"
