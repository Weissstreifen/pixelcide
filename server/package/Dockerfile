# Paper Arena dedicated server. The binary is built by CI (static, runs on any Linux); game/ is the exported
# Linux game, which the server starts headless as bot clients (bot.sh).
FROM debian:bookworm-slim
WORKDIR /srv/paper
COPY paper_server bot.sh ./
COPY levels ./levels
COPY rules ./rules
COPY game ./game
RUN chmod +x ./paper_server ./bot.sh ./game/PaperArena.x86_64
EXPOSE 27500/udp
ENTRYPOINT ["./paper_server"]
