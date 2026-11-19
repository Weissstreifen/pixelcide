Paper Arena dedicated server
============================

Start it (needs Docker with the compose plugin):

    docker compose up -d

It listens on UDP port 27500. Open that port (UDP!) in the firewall / router. Players join from the
game's main menu: "Join server" with  <your server address>:27500

Useful:

    docker compose logs -f          joins, kills, match ends
    docker compose down             stop
    docker compose up -d --build    after replacing files (a new package, another level)

Settings: put a file named .env next to docker-compose.yml, for example

    LEVEL=movement_lab
    PORT=27500
    MAX_PLAYERS=16

LEVEL is a file name from levels/ without .level. Players need the same level in their game (the
game loads it by name when it joins). rules/tuning.json are the gameplay values every player gets
(made in the Feel Studio); camera and volume stay each player's own.
