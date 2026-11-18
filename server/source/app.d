/// paper_server: dedicated UDP server for Paper Arena. See server/README.md and docs/net_protocol.md.
module app;

import std.stdio : writeln, stderr;
import std.getopt;
import std.file : readText;
import std.conv : to;

import protocol;
import server;

enum usage = "Usage: paper_server --level <file.level> [--port 27500] [--rules <tuning.json>] [--max-players 16] [--batch-states]

  --level <path>       level file to play (required), e.g. ../levels/arena_01.level
  --port <n>           UDP port (default 27500)
  --rules <path>       JSON object with tuning overrides, sent to every client (default: none, sends {})
  --max-players <n>    player slots, 1-254 (default 16)
  --batch-states       send other players' states only in the 60 Hz snapshots (less traffic, up to
                       16 ms more latency); by default they are forwarded the moment they arrive
  --help               show this text";

private __gshared bool stopRequested;

extern (C) void onSignal(int) nothrow @nogc @system { stopRequested = true; }

int main(string[] args) {
    string levelPath, rulesPath;
    ushort port = DEFAULT_PORT;
    int maxPlayers = 16;
    bool batchStates = false;
    bool help;
    try {
        getopt(args, std.getopt.config.passThrough,
            "level", &levelPath, "port", &port, "rules", &rulesPath, "max-players", &maxPlayers, "batch-states", &batchStates, "help|h", &help);
    } catch (Exception e) {
        stderr.writeln("error: ", e.msg, "\n\n", usage);
        return 2;
    }
    if (help) { writeln(usage); return 0; }
    if (args.length > 1) { stderr.writeln("error: unknown argument ", args[1], "\n\n", usage); return 2; }
    if (levelPath.length == 0) { stderr.writeln("error: --level is required\n\n", usage); return 2; }
    if (maxPlayers < 1 || maxPlayers > 254) { stderr.writeln("error: --max-players must be 1-254"); return 2; }

    Rules rules;
    if (rulesPath.length) {
        try rules = parseRules(readText(rulesPath));
        catch (Exception e) { stderr.writeln("error: rules ", rulesPath, ": ", e.msg); return 1; }
    }
    LevelInfo level;
    try {
        string warn;
        level = loadLevelInfo(levelPath, warn);
        if (warn.length) stderr.writeln("warning: ", levelPath, ": ", warn);
    } catch (Exception e) { stderr.writeln("error: level ", levelPath, ": ", e.msg); return 1; }
    if (level.spawns.length == 0) { stderr.writeln("error: level ", levelPath, " has no spawn lines"); return 1; }
    if (level.items.length > ushort.max) { stderr.writeln("error: too many pickups"); return 1; }

    Server srv;
    try srv = new Server(level, rules, port, maxPlayers);
    catch (Exception e) { stderr.writeln("error: cannot open UDP port ", port, ": ", e.msg); return 1; }
    srv.immediateStates = !batchStates;

    import core.stdc.signal : signal, SIGINT, SIGTERM;
    signal(SIGINT, &onSignal);
    signal(SIGTERM, &onSignal);

    log("paper_server listening on UDP %s: level %s (hash %08x, %s spawns, %s items), max %s players",
        port, level.name, level.hash, level.spawns.length, level.items.length, maxPlayers);
    log("rules: max_health %s, respawn_time %s, frag_limit %s, pickup_respawn %s, health_respawn %s, " ~
        "health_amount %s%s", rules.maxHealth, rules.respawnTime, rules.fragLimit, rules.pickupRespawn,
        rules.healthRespawn, rules.healthAmount, rulesPath.length ? " (" ~ rulesPath ~ ")" : "");
    srv.run(() => stopRequested);
    srv.shutdown();
    return 0;
}
