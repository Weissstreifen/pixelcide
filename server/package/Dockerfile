# Paper Arena dedicated server. The binary is built by CI (static, runs on any Linux).
FROM debian:bookworm-slim
WORKDIR /srv/paper
COPY paper_server ./paper_server
COPY levels ./levels
COPY rules ./rules
RUN chmod +x ./paper_server
EXPOSE 27500/udp
ENTRYPOINT ["./paper_server"]
