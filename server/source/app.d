/// paper_server: dedicated UDP server for Paper Arena. See server/README.md and docs/net_protocol.md.
module app;

import std.stdio : writeln, stderr;
import std.getopt;
import std.file : readText;
import std.conv : to;

import protocol;
import server;

enum usage = "Usage: paper_server --level <file.level>[,<file.level>...] [--port 27500] [--rules <tuning.json>]
       [--max-players 16] [--round-time 0] [--min-players 0 --bot-cmd \"...\"] [--commands bot] [--ranked]
       [--batch-states]

  --level <paths>      level file to play (required), e.g. ../levels/atoll.level (a bare name like
                       tanker means levels/tanker.level); several separated by commas are a map rotation
  --round-time <s>     a round lasts this many seconds (0 = until the frag limit); then the player with the
                       most frags wins, 16 s winner screen with replays, next level
  --min-players <n>    while humans play, bots fill up to this many players (needs --bot-cmd)
  --bot-cmd <cmd>      command that starts one bot client; {name} and {port} are replaced, e.g.
                       \"godot --headless --path game -- --connect 127.0.0.1:{port} --net-bot --name {name}\"
  --commands <list>    chat commands players may use, comma separated (default: none). bot: /bot add and
                       /bot remove <name> start a vote; more than half of the players saying yes runs it
                       (needs --bot-cmd)
  --ranked             a ranked server: no chat commands at all
  --port <n>           UDP port (default 27500)
  --rules <path>       JSON object with tuning overrides, sent to every client (default: none, sends {})
  --max-players <n>    player slots, 1-254 (default 16)
  --batch-states       send other players' states only in the 60 Hz snapshots (less traffic, up to
                       16 ms more latency); by default they are forwarded the moment they arrive
  --help               show this text";

private __gshared bool stopRequested;

extern (C) void onSignal(int) nothrow @nogc @system { stopRequested = true; }

int main(string[] args) {
    string levelPath, rulesPath, botCmd, commandList;
    bool ranked;
    ushort port = DEFAULT_PORT;
    int maxPlayers = 16;
    int roundTime = 0, minPlayers = 0;
    bool batchStates = false;
    bool help;
    try {
        getopt(args, std.getopt.config.passThrough,
            "level", &levelPath, "port", &port, "rules", &rulesPath, "max-players", &maxPlayers, "batch-states", &batchStates,
            "round-time", &roundTime, "min-players", &minPlayers, "bot-cmd", &botCmd,
            "commands", &commandList, "ranked", &ranked, "help|h", &help);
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
    import std.array : split;
    import std.string : strip;
    LevelInfo[] levels;
    foreach (path; levelPath.split(",")) {
        path = path.strip;
        if (path.length == 0) continue;
        import std.algorithm : canFind, endsWith;
        if (!path.canFind('/') && !path.endsWith(".level")) path = "levels/" ~ path ~ ".level";   // "castle"
        LevelInfo level;
        try {
            string warn;
            level = loadLevelInfo(path, warn);
            if (warn.length) stderr.writeln("warning: ", path, ": ", warn);
        } catch (Exception e) { stderr.writeln("error: level ", path, ": ", e.msg); return 1; }
        if (level.spawns.length == 0) { stderr.writeln("error: level ", path, " has no spawn lines"); return 1; }
        if (level.items.length > ushort.max) { stderr.writeln("error: too many pickups in ", path); return 1; }
        levels ~= level;
    }
    if (levels.length == 0) { stderr.writeln("error: no level\n\n", usage); return 2; }
    auto level = levels[0];

    Server srv;
    try srv = new Server(level, rules, port, maxPlayers);
    catch (Exception e) { stderr.writeln("error: cannot open UDP port ", port, ": ", e.msg); return 1; }
    srv.immediateStates = !batchStates;
    srv.rotation = levels;
    srv.roundTimeMs = roundTime > 0 ? roundTime * 1000L : 0;
    srv.minPlayers = minPlayers;
    import std.algorithm : filter;
    import std.array : array, join;
    srv.botCmd = botCmd.split(" ").filter!(a => a.length > 0).array;
    srv.ranked = ranked;
    foreach (cmd; commandList.split(",")) {
        import std.string : strip, toLower;
        import std.algorithm : canFind;
        auto c = cmd.strip.toLower;
        if (c.length == 0) continue;
        if (!KNOWN_COMMANDS.canFind(c)) { stderr.writeln("warning: unknown command '", c, "' (known: bot)"); continue; }
        srv.commands ~= c;
    }

    import core.stdc.signal : signal, SIGINT, SIGTERM;
    signal(SIGINT, &onSignal);
    signal(SIGTERM, &onSignal);

    log("paper_server listening on UDP %s: level %s (hash %08x, %s spawns, %s items), max %s players",
        port, level.name, level.hash, level.spawns.length, level.items.length, maxPlayers);
    if (levels.length > 1) {
        string names;
        foreach (l; levels) names ~= (names.length ? ", " : "") ~ l.name;
        log("map rotation: %s", names);
    }
    if (roundTime > 0) log("rounds: %s s", roundTime);
    if (ranked) log("ranked server: chat commands are off");
    else if (srv.commands.length) log("chat commands: /%s", srv.commands.join(", /"));
    if (minPlayers > 0) log("bots fill up to %s players%s", minPlayers, botCmd.length ? "" : " - but there is no --bot-cmd");
    log("rules: max_health %s, respawn_time %s, frag_limit %s, pickup_respawn %s, health_respawn %s, " ~
        "health_amount %s%s", rules.maxHealth, rules.respawnTime, rules.fragLimit, rules.pickupRespawn,
        rules.healthRespawn, rules.healthAmount, rulesPath.length ? " (" ~ rulesPath ~ ")" : "");
    srv.run(() => stopRequested);
    srv.shutdown();
    return 0;
}
