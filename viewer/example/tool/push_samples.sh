#!/usr/bin/env bash
# Copies a folder of DICOM files to the folder that
# integration_test/all_files_test.dart reads, on a running Android emulator
# or device, or on a booted iOS simulator.
#
#   tool/push_samples.sh <host_dir> [android|ios] [device id]
#
# Each subfolder of <host_dir> is reported as one study. The example app must
# be installed first (a debug build, for example a `flutter test ...
# --no-uninstall` run, which fails while the folder is empty).
set -euo pipefail

if [[ $# -lt 1 || ! -d "$1" ]]; then
  echo "usage: $0 <host_dir> [android|ios] [device id]" >&2
  exit 64
fi
src="${1%/}"
target="${2:-}"
device="${3:-}"

android_id=dev.mazrou.dicom_tags_viewer_example
ios_id=dev.mazrou.dicomTagsViewerExample

if [[ -z "$target" ]]; then
  if command -v adb >/dev/null && adb devices | grep -qE '\sdevice$'; then
    target=android
  else
    target=ios
  fi
fi

case "$target" in
  android)
    adb_cmd=(adb)
    [[ -n "$device" ]] && adb_cmd+=(-s "$device")
    # Files that adb puts in shared storage are not always visible to the app,
    # so they go into the app's own storage (app_flutter/dicom, the documents
    # directory) through run-as, which needs a debug build of the example.
    staging=/data/local/tmp/dicom_samples
    "${adb_cmd[@]}" shell rm -rf "$staging"
    "${adb_cmd[@]}" push "$src/." "$staging/"
    "${adb_cmd[@]}" shell "run-as $android_id sh -c 'rm -rf app_flutter/dicom && mkdir -p app_flutter && cp -R $staging app_flutter/dicom'"
    "${adb_cmd[@]}" shell rm -rf "$staging"
    count=$("${adb_cmd[@]}" shell "run-as $android_id find app_flutter/dicom -type f" | wc -l | tr -d ' ')
    echo "Copied $count files to app_flutter/dicom of $android_id"
    ;;
  ios)
    container=$(xcrun simctl get_app_container "${device:-booted}" "$ios_id" data)
    dest="$container/Documents/dicom"
    rm -rf "$dest"
    mkdir -p "$dest"
    cp -R "$src/." "$dest/"
    echo "Copied $(find "$dest" -type f | wc -l | tr -d ' ') files to $dest"
    ;;
  *)
    echo "unknown target: $target (use android or ios)" >&2
    exit 64
    ;;
esac
