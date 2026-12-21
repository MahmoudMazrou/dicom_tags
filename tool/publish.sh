#!/usr/bin/env bash
# Publishes a package of this repository to pub.dev.
#
#   tool/publish.sh core     [--dry-run]
#   tool/publish.sh viewer   [--dry-run]
#   tool/publish.sh codecs   [--dry-run]
#
# The root .pubignore leaves viewer/ and codecs/ out of the core package, and
# pub applies that file to every folder of the repository. So the companion
# packages are published from a clean copy outside the repository: only the
# files tracked by git, without pubspec_overrides.yaml (the published package
# must resolve dicom_tags from pub.dev, so publish core first).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
pkg="${1:-}"
shift || true
args=("$@")

case "$pkg" in
  core)
    cd "$root"
    exec dart pub publish ${args[@]+"${args[@]}"}
    ;;
  viewer) pub=(flutter pub publish) ;;
  codecs) pub=(dart pub publish) ;;
  *)
    echo "Usage: tool/publish.sh core|viewer|codecs [--dry-run|--force]" >&2
    exit 64
    ;;
esac

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
(cd "$root/$pkg" && git ls-files -z . | tar --null -T - -cf -) | (cd "$tmp" && tar -xf -)
find "$tmp" -name pubspec_overrides.yaml -delete

echo "Publishing $pkg from a clean copy in $tmp"
cd "$tmp"
"${pub[@]}" ${args[@]+"${args[@]}"}
