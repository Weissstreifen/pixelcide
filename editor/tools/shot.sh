#!/bin/sh
# Runs the editor in a headless kwin session and saves a screenshot after a test script:
#   tools/shot.sh /abs/out.png [--fresh] [--script "step;step"] [file.level]
# See parin_kit/tools/shot.sh and editor/README.md for the steps.
here="$(cd "$(dirname "$0")/.." && pwd)"
SIZE="${SIZE:-1600x960}" exec "$here/../../parin_kit/tools/shot.sh" "$here/paper_editor" "$@"
