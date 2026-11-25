Paper Arena dedicated server
============================

Start it (needs Docker with the compose plugin):

    docker compose up -d

It listens on UDP port 27500. Open that port (UDP!) in the firewall / router. Players join from the
game's main menu: "Join server" with  <your server address>:27500

Useful:

    docker compose logs -f          joins, kills, round ends, map changes, bots
    docker compose down             stop
    docker compose up -d --build    after replacing files (a new package, another level)

Settings: put a file named .env next to docker-compose.yml, for example

    MAPS=atoll,bastion,tanker,launchpad,treehouse
    ROUND_TIME=600
    MIN_PLAYERS=6
    PORT=27500
    MAX_PLAYERS=16
    SERVER_COMMANDS=

(.env.example has all of them with notes.)

MAPS is the map rotation: file names from levels/ without .level, separated by commas (one name = always
that map). Every round lasts ROUND_TIME seconds; then the player with the most frags wins the round (16 s
winner screen) and the next map loads for everyone. Players need the same maps in their game (it loads
them by name).

MIN_PLAYERS: while at least one human plays, the server starts bots until there are this many players, and
lets a bot go when another human joins (0 = no bots). Bots are the game itself running headless in the
container (game/, bot.sh); each one takes some CPU and ~150 MB of memory. Without humans there are no bots.

SERVER_COMMANDS: chat commands players may use, separated by commas; empty (the default) = none.
  bot   "/bot add" and "/bot remove <name>" start a vote: every player gets the question on the left of
        the screen (1 = yes, 2 = no; or /yes, /no in the chat); when more than half of the players say yes,
        a bot joins / leaves. Votes run 20 s. A bot added or removed this way stays so until the server is
        empty again. Needs bots to be possible (bot.sh).

rules/tuning.json are the gameplay values every player gets (made in the Feel Studio); camera and volume
stay each player's own. (LEVEL from older versions is replaced by MAPS.)
