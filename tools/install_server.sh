#!/usr/bin/env bash
# Installs (or updates) the Pixelcide dedicated server on this machine, in Docker:
#   /home/<user>/pixelcide_server  (default user: ecsomie), started with docker compose up -d.
#
# On the server, as the user (it needs to be in the docker group) or with sudo:
#
#   git clone <this repository> ~/pixel_shooter
#   cd ~/pixel_shooter && tools/install_server.sh
#
# Update later:   cd ~/pixel_shooter && tools/install_server.sh      (it runs git pull itself)
#
# By default the checkout is updated (git pull, as the checkout's owner) and the server is built from it
# inside Docker (openD in a build stage, no compiler needed on the machine). Alternatively install a release
# package:
#
#   tools/install_server.sh --package pixelcide-server-linux-x86_64.tar.gz
#
# Options:
#   --package FILE   install a server package from the Forgejo release instead of building from source
#   --user NAME      the user that owns and runs the server (default: ecsomie)
#   --dir PATH       install here instead of /home/<user>/pixelcide_server
#   --maps LIST      map rotation of a new install (default atoll,bastion,tanker,launchpad,treehouse; .env is kept)
#   --port PORT      UDP port of a new install (default 27500; an existing .env is kept)
#   --open-firewall  also allow the UDP port in ufw, if ufw is active (needs sudo)
#   --no-pull        build from the checkout as it is (no git pull)
#
# The settings in <dir>/.env (MAPS, ROUND_TIME, MIN_PLAYERS, PORT, MAX_PLAYERS, SERVER_COMMANDS) survive updates; levels, rules (the gameplay
# values of data/tuning.json) and the server itself are replaced.
set -euo pipefail

PACKAGE=""
OWNER="ecsomie"
DIR=""
MAPS="atoll,bastion,tanker,launchpad,treehouse"
PORT="27500"
OPEN_FW=0
PULL=1
REPO="$(cd "$(dirname "$0")/.." && pwd)"
SELF="$REPO/tools/$(basename "$0")"
ARGS=("$@")

while [ $# -gt 0 ]; do
    case "$1" in
        --package) PACKAGE="$2"; shift 2 ;;
        --user) OWNER="$2"; shift 2 ;;
        --dir) DIR="$2"; shift 2 ;;
        --maps|--level) MAPS="$2"; shift 2 ;;
        --port) PORT="$2"; shift 2 ;;
        --open-firewall) OPEN_FW=1; shift ;;
        --no-pull) PULL=0; shift ;;
        -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
        *) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
done

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# --- checks
id "$OWNER" > /dev/null 2>&1 || die "there is no user '$OWNER' (--user)"
HOME_DIR=$(getent passwd "$OWNER" | cut -d: -f6)
[ -n "$DIR" ] || DIR="$HOME_DIR/pixelcide_server"
command -v docker > /dev/null || die "docker is not installed (https://docs.docker.com/engine/install/)"
docker compose version > /dev/null 2>&1 || die "the docker compose plugin is missing (package docker-compose-plugin)"
ME=$(id -un)
if [ "$ME" != "root" ] && [ "$ME" != "$OWNER" ]; then
    die "run this as $OWNER or with sudo"
fi
if [ "$ME" = "$OWNER" ] && ! docker info > /dev/null 2>&1; then
    die "$OWNER can't use docker: sudo usermod -aG docker $OWNER (then log in again), or run this with sudo"
fi

# --- the game was called Paper Arena: an old install in ~/pixel_shooter_server moves to the new place
OLD_DIR="$HOME_DIR/pixel_shooter_server"
if [ "$DIR" = "$HOME_DIR/pixelcide_server" ] && [ -d "$OLD_DIR" ] && [ ! -e "$DIR" ]; then
    say "Moving the old install $OLD_DIR to $DIR (Paper Arena is Pixelcide now; .env is kept)"
    (cd "$OLD_DIR" && docker compose down --remove-orphans) || true
    mv "$OLD_DIR" "$DIR"
fi
docker rm -f paper-arena-server > /dev/null 2>&1 || true   # the old container (it would hold the port)

# --- update the checkout first (building from source)
if [ -z "$PACKAGE" ] && [ "$PULL" = 1 ] && [ -d "$REPO/.git" ]; then
    REPO_OWNER=$(stat -c %U "$REPO")
    rgit() { git -c safe.directory="$REPO" -C "$REPO" "$@"; }
    before=$(rgit rev-parse HEAD)
    say "Updating the checkout in $REPO (git pull)"
    if [ "$ME" = "$REPO_OWNER" ]; then
        rgit pull --ff-only || die "git pull failed - fix the checkout, or run with --no-pull"
    else
        sudo -u "$REPO_OWNER" -H git -C "$REPO" pull --ff-only || die "git pull failed - fix the checkout, or run with --no-pull"
    fi
    if [ "$(rgit rev-parse HEAD)" != "$before" ]; then
        say "Updated to $(rgit log -1 --format='%h %s'); starting the new install script"
        exec bash "$SELF" --no-pull "${ARGS[@]}"
    fi
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
NEW="$WORK/new"
mkdir -p "$NEW/rules"

# --- what goes into the install directory
if [ -n "$PACKAGE" ]; then
    [ -f "$PACKAGE" ] || die "no such file: $PACKAGE"
    say "Using the server package $PACKAGE"
    tar -xzf "$PACKAGE" -C "$WORK"
    [ -f "$WORK/pixelcide-server/docker-compose.yml" ] || die "not a Pixelcide server package: $PACKAGE"
    cp -r "$WORK/pixelcide-server/." "$NEW/"
else
    [ -f "$REPO/server/package/Dockerfile.source" ] || die "run this from a checkout of the repository (or give --package)"
    say "Building from the checkout in $REPO ($(git -C "$REPO" log -1 --format='%h %s' 2>/dev/null || echo 'no git'))"
    mkdir -p "$NEW/src/server" "$NEW/src/common"
    cp -r "$REPO/server/source" "$NEW/src/server/"
    cp -r "$REPO/common/source" "$NEW/src/common/"
    cp "$REPO/server/package/Dockerfile.source" "$NEW/Dockerfile"
    cp "$REPO/server/package/docker-compose.yml" "$REPO/server/package/README.txt" "$REPO/server/package/bot.sh" \
        "$REPO/server/package/.env.example" "$NEW/"
    # the game, for the bot clients (the image downloads the Godot binary and imports the project)
    mkdir -p "$NEW/src/game/tools"
    cp -r "$REPO/project.godot" "$REPO/icon.svg" "$REPO/scenes" "$REPO/scripts" "$REPO/assets" "$REPO/levels" \
        "$REPO/data" "$NEW/src/game/"
    cp "$REPO/tools/fetch_godot.py" "$NEW/src/game/tools/"
    cp -r "$REPO/levels" "$NEW/"
    if [ -f "$REPO/data/tuning.json" ]; then cp "$REPO/data/tuning.json" "$NEW/rules/"; else echo '{}' > "$NEW/rules/tuning.json"; fi
fi

# --- install / update (the settings in .env stay)
say "Installing into $DIR"
mkdir -p "$DIR"
rm -rf "$DIR/levels" "$DIR/rules" "$DIR/src" "$DIR/paper_server" "$DIR/game" "$DIR/bot.sh"
cp -r "$NEW/." "$DIR/"
if [ ! -f "$DIR/.env" ]; then
    printf 'MAPS=%s\nROUND_TIME=600\nMIN_PLAYERS=6\nPORT=%s\nMAX_PLAYERS=16\n# chat commands (comma separated, empty = none), e.g. bot: /bot add, /bot remove <name> by vote\nSERVER_COMMANDS=\n' "$MAPS" "$PORT" > "$DIR/.env"
    say "New settings: $DIR/.env (MAPS=$MAPS, PORT=$PORT)"
else
    # older installs: LEVEL (one map) became MAPS (the rotation), plus rounds and bots
    if ! grep -q '^MAPS=' "$DIR/.env"; then
        sed -i '/^LEVEL=/d' "$DIR/.env"
        printf 'MAPS=%s\nROUND_TIME=600\nMIN_PLAYERS=6\n' "$MAPS" >> "$DIR/.env"
        say "Settings updated: map rotation MAPS=$MAPS, 10 min rounds, bots up to 6 players ($DIR/.env)"
    fi
    # SERVER_COMMANDS (chat commands) is new: off unless set
    if ! grep -q '^SERVER_COMMANDS=' "$DIR/.env"; then
        printf '# chat commands (comma separated, empty = none), e.g. bot: /bot add, /bot remove <name> by vote\nSERVER_COMMANDS=\n' >> "$DIR/.env"
        say "Settings: added SERVER_COMMANDS= (chat commands off) to $DIR/.env"
    fi
    # a rotation naming maps that no longer exist (the old castle, western, ...): the current default
    OLD_MAPS=$(grep -E '^MAPS=' "$DIR/.env" | cut -d= -f2)
    for m in ${OLD_MAPS//,/ }; do
        if [ ! -f "$DIR/levels/$m.level" ]; then
            sed -i "s/^MAPS=.*/MAPS=$MAPS/" "$DIR/.env"
            say "Map rotation updated: $OLD_MAPS -> $MAPS (a map was removed)"
            break
        fi
    done
    say "Keeping the settings in $DIR/.env"
fi
[ "$ME" = "root" ] && chown -R "$OWNER:$(id -gn "$OWNER")" "$DIR"
PORT=$(grep -E '^PORT=' "$DIR/.env" | cut -d= -f2 || true)
PORT=${PORT:-27500}

# --- firewall
if [ "$OPEN_FW" = 1 ]; then
    if [ "$ME" = "root" ] && command -v ufw > /dev/null && ufw status 2>/dev/null | grep -q "Status: active"; then
        say "Allowing UDP $PORT in ufw"
        ufw allow "$PORT/udp" > /dev/null
    else
        echo "(--open-firewall: needs sudo and an active ufw; skipped)"
    fi
fi

# --- build + start (as the owner if it may use docker, else as root)
say "Building and starting (docker compose up -d --build; the first build downloads openD, a few minutes)"
if [ "$ME" = "root" ] && id -nG "$OWNER" | grep -qw docker; then
    sudo -u "$OWNER" -H bash -c "cd '$DIR' && docker compose up -d --build --remove-orphans"
else
    (cd "$DIR" && docker compose up -d --build --remove-orphans)
fi
sleep 2
(cd "$DIR" && docker compose ps && docker compose logs --tail 3)

cat <<EOF

Pixelcide server is running: UDP port $PORT, files in $DIR
  Players join with:  <this server's address>:$PORT   (main menu > Join server)
  Logs:               cd $DIR && docker compose logs -f
  Stop / start:       docker compose down / docker compose up -d   (in $DIR)
  Settings:           $DIR/.env (MAPS, ROUND_TIME, MIN_PLAYERS, PORT, MAX_PLAYERS), then: docker compose up -d
  Update:             cd $REPO && tools/install_server.sh   (pulls the newest version itself)
UDP port $PORT must be open in the firewall / router / cloud security group.
EOF
