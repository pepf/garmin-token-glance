#!/usr/bin/env bash
# Usage: ./build.sh        build all devices
#        ./build.sh run [device]   build one and launch it in the running simulator
set -euo pipefail
SDK="$(tr -d '\n' < "$HOME/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg")"
cd "$(dirname "$0")"
mkdir -p bin

build() { j=monkey.jungle; [[ $1 == instinct2 ]] && j=monkey-instinct2.jungle; "$SDK/bin/monkeyc" -f "$j" -d "$1" -o "bin/claude-usage-$1.prg" -y developer_key -l 3 -w; }

if [[ "${1:-}" == run ]]; then
    d="${2:-venu445mm}"
    build "$d"
    "$SDK/bin/monkeydo" "bin/claude-usage-$d.prg" "$d"
else
    DEV="$HOME/Library/Application Support/Garmin/ConnectIQ/Devices"
    for d in instinct2 venu445mm venu441mm instinct3solar45mm fenix843mm fenix847mm fenix8pro47mm fenix8solar47mm fenix8solar51mm fenix943mm fenix947mm fenix9pro43mm fenix9pro47mm fenix9pro51mm fenix9prosolar47mm fenix9prosolar51mm; do
        [[ -d "$DEV/$d" ]] || { echo "=== $d: skipped, device file not installed"; continue; }
        echo "=== $d"; build "$d"
    done
fi
