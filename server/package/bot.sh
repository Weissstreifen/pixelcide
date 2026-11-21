#!/bin/sh
# Starts one bot client; the server runs this for every bot it needs (--bot-cmd "./bot.sh {name} {port}").
# The bot is the game itself, headless, with the bot AI playing: game/PaperArena.x86_64 (the exported game,
# server package from CI) or game/godot + the project (built from source).
cd "$(dirname "$0")/game" || exit 1
if [ -x ./PaperArena.x86_64 ]; then
    exec ./PaperArena.x86_64 --headless -- --connect "127.0.0.1:$2" --net-bot --mute --name "$1"
fi
exec ./godot --headless --path . -- --connect "127.0.0.1:$2" --net-bot --mute --name "$1"
