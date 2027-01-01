#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
flutter_command="${FLUTTER_COMMAND:-$(command -v flutter)}"
sdk_root="$(python3 -c 'import os,sys; print(os.path.dirname(os.path.dirname(os.path.realpath(sys.argv[1]))))' "$flutter_command")"
font_dir="$sdk_root/bin/cache/artifacts/material_fonts"
names=(Regular Medium SemiBold Bold ExtraBold ExtraLight Light Thin Black)
sources=(Regular Medium Bold Bold Bold Light Light Thin Black)
for name in "${names[@]}"; do
  if [[ -e "assets/brand/DMSans-$name.ttf" ]]; then
    echo "Refusing to overwrite assets/brand/DMSans-$name.ttf" >&2
    exit 1
  fi
done
cleanup() {
  for name in "${names[@]}"; do rm -f "assets/brand/DMSans-$name.ttf"; done
}
trap cleanup EXIT
for i in "${!names[@]}"; do
  cp "$font_dir/Roboto-${sources[$i]}.ttf" "assets/brand/DMSans-${names[$i]}.ttf"
done
FLUTTER_ROOT="$sdk_root" "$flutter_command" test --no-pub tool/store_listing/capture_test.dart
