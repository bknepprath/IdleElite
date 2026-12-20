$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "lib\godot-processes.ps1")
$jsonPath = Join-Path $projectRoot "docs\activity-database.json"
$auditScriptPath = Join-Path $projectRoot "scripts\audit-activity-database.ps1"
$contractDocPath = Join-Path $projectRoot "docs\activity-database-contract.md"
$catalogPath = Join-Path $projectRoot "scripts\activity_data\catalog.gd"
$exportPresetsPath = Join-Path $projectRoot "export_presets.cfg"
$docsHtmlPath = Join-Path $projectRoot "docs\activity-database.html"
$docsScriptPath = Join-Path $projectRoot "docs\activity-docs.js"

foreach ($path in @($jsonPath, $auditScriptPath, $contractDocPath, $catalogPath, $exportPresetsPath, $docsHtmlPath, $docsScriptPath)) {
    Assert-True (Test-Path -LiteralPath $path) "Missing activity database contract file: $path"
}

$jsonRaw = Get-Content -LiteralPath $jsonPath -Raw
$contractDoc = Get-Content -LiteralPath $contractDocPath -Raw
$catalog = Get-Content -LiteralPath $catalogPath -Raw
$exportPresets = Get-Content -LiteralPath $exportPresetsPath -Raw
$docsHtml = Get-Content -LiteralPath $docsHtmlPath -Raw
$docsScript = Get-Content -LiteralPath $docsScriptPath -Raw

Assert-True ($contractDoc -match 'docs/activity-database\.json.*source of truth') "Contract doc must state that JSON is the source of truth."
Assert-True ($contractDoc -match '\.\\scripts\\audit-activity-database\.ps1') "Contract doc must include the audit command."
Assert-True ($catalog -match 'const ACTIVITY_DATABASE_PATH := "res://docs/activity-database\.json"') "Runtime catalog must load the source activity database JSON."
Assert-True ($catalog -match 'push_error\("Failed to load required activity database: %s" % ACTIVITY_DATABASE_PATH\)') "Runtime catalog should report the catalog-owned database path."
Assert-True ($exportPresets -match 'include_filter="[^"]*docs/activity-database\.json') "Android export must include docs/activity-database.json."
try {
    $database = $jsonRaw | ConvertFrom-Json
} catch {
    throw "docs/activity-database.json must be valid JSON. $($_.Exception.Message)"
}
$halloween = $database.seasonal_events.'halloween-2026'
$christmas = $database.seasonal_events.'christmas-2026'
Assert-True ($halloween.first_day -eq 20261031 -and $halloween.last_day -eq 20261031) "Trick or Treat must only run on Halloween."
Assert-True ($christmas.first_day -eq 20261213 -and $christmas.last_day -eq 20261227) "The Workshop must close at local midnight starting December 28."
$gearRules = $database.global_rules.arena_gear
Assert-True ($gearRules.shiny_multiplier -eq 10 -and $gearRules.shiny_plus_multiplier -eq 10) "Each shiny tier must be ten times rarer than the previous one."
foreach ($arena in $gearRules.sets) {
    $pace = $gearRules.offline_pace.($arena.action)
    $activity = ($database.skills | Where-Object id -eq 'fight').actions | Where-Object id -eq $arena.action
    Assert-True ($pace.Count -ge 2 -and $pace[0][0] -eq $activity.unlock -and $pace[-1][0] -eq 99) "Missing offline combat range for $($arena.action)."
    $prior = @(0,0,0,0,0)
    foreach ($row in $pace) {
        Assert-True ($row.Count -eq 5 -and $row[0] -gt $prior[0]) "Invalid offline level samples for $($arena.action)."
        Assert-True ($row[1] -ge $row[2] -and $row[3] -ge $row[4] -and $row[3] -ge $row[1] -and $row[4] -ge $row[2]) "Invalid offline kills or clears for $($arena.action)."
        foreach ($column in 1..4) {
            Assert-True ($row[$column] -ge $prior[$column]) "Offline combat rates cannot decrease on level up for $($arena.action)."
        }
        $prior = $row
    }
    $total = 0.0
    foreach ($piece in $arena.drops) {
        Assert-True ($piece.odds -gt 0) "Each arena drop must have positive odds."
        $total += (1.0 + 0.1 + 0.01) / $piece.odds
    }
    Assert-True ($total -lt 1.0) "The drop table for $($arena.action) must leave room for misses."
}
Assert-True ($gearRules.clear_bonus_rolls -eq 4) "Final arena clears must grant four bonus rolls."
Assert-True ($gearRules.repeat_xp_odds_unit -gt 0) "Repeat equipment XP needs a positive odds unit."
$tiers = $database.global_rules.tier_medals
$perks = $database.global_rules.tier_support_goals
Assert-True (($perks.medal_level -join ',') -eq '1,2,3' -and ($perks.stat -join ',') -eq 'accuracy,stamina,time') "Banners must cycle through success, stamina and time in that order."
Assert-True ($perks[0].amount -eq 12 -and $perks[1].amount -eq 0.06 -and $perks[2].amount -eq 0.05) "The opening ranks give 12 points of success, 6% stamina savings and 5% less time."
Assert-True ($perks[0].final_stat -eq 'mastery' -and $perks[1].fishing_stat -eq 'food') "Final banners grant medal XP and Fishing grants food."
foreach ($skill in $database.skills) {
    $targets = @($tiers.medals_per_rank.($skill.id))
    Assert-True ($targets.Count -gt 0 -and @($targets | Where-Object { $_ -lt 1 -or $_ -ne [int]$_ }).Count -eq 0) "Each $($skill.id) tier needs a positive medal goal."
}
$steps = $tiers.post_gold_basis_points
Assert-True ($steps.Count -eq 17) "Banner bonuses must cover ranks 4 through 20."
$last = 500
foreach ($step in $steps) {
    Assert-True ($step -gt 0 -and $step -eq [int]$step -and $step -lt $last) "Each extra rank must taper to a positive whole number of basis points."
    $last = $step
}
Assert-True ($steps[6] -eq 15 -and $steps[-1] -eq 1) "Rank 10 adds 0.15 and rank 20 still adds 0.01."
Assert-True ($tiers.mastery_per_rank_above_gold -eq 0.01) "A complete banner must retain its total 17% post-Gold medal XP."
$thieving = ($database.skills | Where-Object id -eq 'thieving').actions
$street = $thieving | Where-Object id -eq 'steal-the-whole-street'
Assert-True ($street.unlock -eq 10 -and $street.presentation.stage -eq 'street' -and $street.production_tier_perks_exempt) "Street must be available at 10 without shifting neighboring medal bonuses."
Assert-True ($tiers.medals_per_rank.thieving[0] -eq 8) "Adding Street must not increase the cost of a Tier 1 rank."
Assert-True ($database.global_rules.thieving_jail_cap_cycles -gt 0 -and $database.global_rules.thieving_early_jail_cap_seconds -ge 6) "Thieving waits need positive limits."
Assert-True ($street.street.payout.scrapwood -gt 0 -and $street.street.payout.berries -gt 0) "Completing a street rewards materials."
Assert-True (($street.street.upgrade_at -join ',') -eq '3,12,30') "Crowbar milestones must agree with the Street progression."
Assert-True (@($street.street.work.psobject.Properties).Count -eq 9) "The sack tracks seven objects, the shop and the sun."
foreach ($item in $street.street.work.psobject.Properties) {
    Assert-True ($item.Value -gt 0 -and $item.Value -eq [int]$item.Value) "Each street object needs a positive whole number of successes."
}
foreach ($link in $street.street.links.psobject.Properties) {
    Assert-True ($street.street.work.($link.Name) -gt 0 -and $street.street.work.($link.Value) -gt 0 -and $link.Name -ne $link.Value) "A linked pull must reference two different props."
}
$buildingActions = ($database.skills | Where-Object id -eq 'build').actions
foreach ($projectId in @('assemble-spyglass','weave-selective-net','repair-waterwheel')) {
    $project = $buildingActions | Where-Object id -eq $projectId
    Assert-True ($project.mastery_enabled -eq $false -and $project.xp -gt 0) "One-time project $projectId must grant skill XP without an unreachable medal."
}
$net = $database.global_rules.production.waterwheel.river_net
Assert-True ($net.active_fishing_reserve -eq $database.global_rules.production.recipes.'mix-fishing-bait'.outputs.bait) "An active baited Fishing spot gets priority for one batch."
Assert-True ($net.input.bait -eq 1 -and $net.levels.Count -eq 3) "River Net needs a bait cost and three levels."
foreach ($level in $net.levels) {
    Assert-True ($level.seconds -ge 1 -and $level.limit -ge $level.catch.sand -and $level.limit -ge $level.catch.softwood) "River Net timing and storage must fit each catch."
    Assert-True ($level.cost.lens -gt 0 -and $level.cost.'wooden-parts' -gt 0 -and $level.catch.sand -gt 0 -and $level.catch.softwood -gt 0) "River Net requires positive costs and output."
}
$orchardRules = $database.global_rules.production.orchard
Assert-True (($orchardRules.upgrades.hive.'empty-bottle' -join ',') -eq '12,24,48') "Hive levels require 12, 24 and 48 bottles."
Assert-True (($orchardRules.picks_per_action -join ',') -eq '1,2,4,8') "Each basket level must double orchard pick width."
Assert-True ($orchardRules.picks_per_action.Count -eq (1 + $orchardRules.upgrades.basket.Count) -and $orchardRules.picks_per_action[-1] -eq $orchardRules.bushes_per_row) "The final basket must pick a full row."
Assert-True ($docsHtml -match '<script src="activity-docs\.js"></script>') "Activity database HTML must load the docs fetch script."
Assert-True ($docsHtml -notmatch 'IDLE_ELITE_ACTIVITY_DATABASE') "Activity database HTML must not embed a second activity database."
Assert-True ($docsScript -match 'const databasePath = "activity-database\.json"') "Activity docs must use the relative JSON database path."
Assert-True ($docsScript -match 'fetch\(databasePath\)') "Activity docs must fetch the source JSON over HTTP."

Write-Output "activity-database-contracts-ok"
