#!/bin/bash
# Runs the plugin inside a real, headless KOReader. Run setup.sh first.
#
#   tests/run.sh              all offline cases, in parallel
#   tests/run.sh picker ...   only these cases
#   tests/run.sh live_update  updates an old version from the real GitHub release
set -uo pipefail

tests="$(cd "$(dirname "$0")" && pwd)"
cache="$tests/.cache"
plugin=plugins/sleepscreencover.koplugin
all="picker library menu_reader menu_library updater
     break_api_gone break_module_gone break_api_error break_uimanager break_viewer break_menu_gone break_updater"

[ -d "$cache/ko" ] || { echo "Run tests/setup.sh first" >&2; exit 1; }

# The break_* cases simulate KOReader (or our own code) changing under the plugin's feet:
# either here by editing a copy of the code, or at runtime in scenarios/breakage.lua.
run_case() {
    local name="$1" scenario="$1" file="" expr="" run="$cache/runs/$1"
    case "$name" in
        menu_*) scenario=menu ;;
        break_*) scenario=breakage ;;
    esac
    case "$name" in
        break_api_gone) file=frontend/apps/filemanager/filemanagerbookinfo.lua expr='s/setCustomCoverFromImage/setCoverRenamed/' ;;
        break_module_gone) file=$plugin/sleepscreencover_picker.lua expr='s#ui/widget/imageviewer#ui/widget/imageviewer_gone#' ;;
        break_menu_gone) file=frontend/apps/reader/modules/readermenu.lua expr='s/self.menu_items.screensaver = /self.menu_items.screensaver_renamed = /' ;;
        break_updater) file=$plugin/sleepscreencover_updater.lua expr='s#"libs/libkoreader-lfs"#"libs/gone"#' ;;
        live_update) file=$plugin/_meta.lua expr='s/version = ".*"/version = "0.0.1"/' ;;
    esac
    rm -rf "$run" && mkdir -p "$run/home" "$run/shots"
    cp -Rc "$cache/ko" "$run/ko"
    mkdir "$run/ko/$plugin" "$run/ko/plugins/zztestdriver.koplugin"
    cp "$tests"/../*.lua "$run/ko/$plugin/"
    cp "$tests/driver.lua" "$run/ko/plugins/zztestdriver.koplugin/main.lua"
    echo 'return { fullname = "Test driver", description = "Test driver" }' > "$run/ko/plugins/zztestdriver.koplugin/_meta.lua"
    cp "$cache/omnibus.epub" "$run/home/"
    # No network access at startup
    echo 'return { ["sleepscreencover"] = { ["auto_update"] = false } }' > "$run/home/settings.reader.lua"
    if [ -n "$file" ]; then
        cp "$run/ko/$file" "$run/before"
        sed -i '' "$expr" "$run/ko/$file"
        if cmp -s "$run/before" "$run/ko/$file"; then
            echo "TEST FAIL $file has changed: the simulated breakage no longer applies" > "$run/log.txt"
            return
        fi
    fi
    cd "$run/ko" || return
    KO_HOME="$run/home" TEST_CASE="$name" TEST_SCENARIO="$tests/scenarios/$scenario.lua" TEST_SHOTS="$run/shots" \
    SDL_VIDEODRIVER=dummy EMULATE_READER_W="${W:-1072}" EMULATE_READER_H="${H:-1448}" EMULATE_READER_DPI=300 LC_ALL=en_US.UTF-8 \
        perl -e 'alarm shift; exec @ARGV' 90 ./luajit reader.lua "$run/home/omnibus.epub" > "$run/log.txt" 2>&1
}

cases="${*:-$all}"
for name in $cases; do run_case "$name" & done
wait

status=0
for name in $cases; do
    log="$cache/runs/$name/log.txt"
    passed=$(grep -ac '^TEST PASS' "$log")
    if grep -aq '^TEST DONE' "$log" && ! grep -aq '^TEST FAIL' "$log"; then
        echo "ok    $name ($passed checks)"
    else
        status=1
        echo "FAIL  $name: see $log"
        grep -a '^TEST FAIL\|SleepScreenCover' "$log" | sed 's/^/        /'
        grep -aq '^TEST DONE' "$log" || tail -5 "$log" | sed 's/^/        /'
    fi
done
exit $status
