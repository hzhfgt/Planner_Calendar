#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/planner-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

planner=(ios/Shared/PlannerWidgetData.swift ios/Planner/PlannerFiles.swift)
models=ios/Planner/PlannerUI/PlannerModels.swift
health=(ios/Planner/Health/HealthModels.swift ios/Planner/Health/HealthStorage.swift)

run() {
    local suite=$1
    shift
    swiftc "$@" "tests/$suite.swift" -o "$work/$suite"
    "$work/$suite"
}

run planner-native-data "$models" "${planner[@]}"
run health-data "${health[@]}"
run meal-ai ios/Planner/Health/HealthModels.swift ios/Planner/Health/MealAIService.swift
run backup-archive -lz "$models" "${planner[@]}" "${health[@]}" \
    ios/Planner/Backup/BackupZipArchive.swift ios/Planner/Backup/AppBackupService.swift
run widget-data "${planner[@]}"
swift tests/assets.swift "$@"
swiftc ios/Shared/PlannerWidgetData.swift ios/PlannerWidget/PlannerWidgetView.swift \
    tests/widget-render.swift -o "$work/widget-render"
"$work/widget-render" "${PLANNER_PREVIEWS:-$work/previews}"
