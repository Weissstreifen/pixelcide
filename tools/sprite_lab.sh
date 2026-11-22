#!/usr/bin/env bash
# Sprite Lab: every sprite in assets/sprites/ big and in 3D, updated live while you draw (save the PNG).
# The game itself (godot --path .) also reloads sprites live.
cd "$(dirname "$0")/.."
exec godot --path . -- --sprites "$@"
