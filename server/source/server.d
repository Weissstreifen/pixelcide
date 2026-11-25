/// The Paper Arena match server: connections, reliable channel, match rules (docs/net_protocol.md).
module server;

import std.socket;
import std.stdio : stdout;
import std.format : format;
import std.random : Random, uniform, unpredictableSeed;
import std.math : sqrt, isFinite, PI;
import std.algorithm : min, max;
import std.datetime.systime : Clock;
import core.time : MonoTime, Duration, msecs, usecs;

import protocol;
import paper.levelfile;

enum long TIMEOUT_MS = 5000;
enum long RESTART_DELAY_MS = 16000;    // winner screen after a frag limit (same level again), with the replays
enum long INTERMISSION_MS = 16000;     // winner screen + the replays of the round's best kills, then the next level
enum size_t MAX_UNACKED = 2000;
enum int HITS_PER_SECOND = 60;
enum float DAMAGE_CAP = 400;
enum ubyte WEAPON_WORLD = 5;  // falling out of the level
enum float SPAWN_RANDOM = 8;   // meters of randomness added to the spawn score
enum float SPAWN_LIFT = 0.05f; // spawn y offset so feet do not start inside the floor

/// The rule keys the server reads itself (defaults as in the spec) plus the raw JSON sent to the clients.
struct Rules {
    float maxHealth = 100;
    float respawnTime = 2;
    int fragLimit = 25;       // 0 = endless
    float pickupRespawn = 15;
    float healthRespawn = 20;
    float healthAmount = 25;
    string json = "{}";
}

/// Parses a rules JSON object. Throws on invalid JSON or a non-object.
Rules parseRules(string text) {
    import std.json : parseJSON, JSONType, JSONValue;
    auto j = parseJSON(text);
    if (j.type != JSONType.object) throw new Exception("rules file must contain a JSON object");
    if (text.length > ushort.max) throw new Exception("rules file is larger than 65535 bytes");
    Rules r;
    r.json = text;
    double num(string key, double def) {
        auto p = key in j.object;
        if (p is null) return def;
        switch (p.type) {
        case JSONType.integer: return cast(double) p.integer;
        case JSONType.uinteger: return cast(double) p.uinteger;
        case JSONType.float_: return p.floating;
        case JSONType.true_: return 1;
        case JSONType.false_: return 0;
        default: throw new Exception("rules key " ~ key ~ " is not a number");
        }
    }
    r.maxHealth = cast(float) num("char.max_health", r.maxHealth);
    r.respawnTime = cast(float) num("char.respawn_time", r.respawnTime);
    r.fragLimit = cast(int) num("game.frag_limit", r.fragLimit);
    r.pickupRespawn = cast(float) num("game.pickup_respawn", r.pickupRespawn);
    r.healthRespawn = cast(float) num("game.health_respawn", r.healthRespawn);
    r.healthAmount = cast(float) num("game.health_amount", r.healthAmount);
    if (!(r.maxHealth > 0)) r.maxHealth = 1;
    if (!(r.respawnTime >= 0)) r.respawnTime = 0;
    return r;
}

unittest {
    auto r = parseRules(`{"char.max_health": 150, "game.frag_limit": 3, "game.health_respawn": 2.5, "x": "y"}`);
    assert(r.maxHealth == 150 && r.fragLimit == 3 && r.healthRespawn == 2.5f && r.respawnTime == 2);
    assert(r.json.length > 10);
    bool threw;
    try parseRules("[1]"); catch (Exception) threw = true;
    assert(threw);
}

struct SpawnPoint { float[3] pos; float yaw; int team; } // yaw in radians; team 0 any, 1 / 2 (team modes)
struct Item { string kind; bool available = true; long respawnAt; }

/// Spawn points and items of a level file.
struct LevelInfo {
    string name;     // file stem
    uint hash;       // FNV-1a of the file bytes
    uint rawSize;    // file size
    immutable(ubyte)[] packed;   // the file, zlib-compressed: sent to players who don't have this version
    SpawnPoint[] spawns;
    Item[] items;
}

LevelInfo loadLevelInfo(string path, out string warning) {
    import std.file : read;
    import std.path : baseName, stripExtension;
    auto bytes = cast(ubyte[]) read(path);
    LevelInfo li;
    li.name = baseName(path).stripExtension;
    li.hash = fnv1a(bytes);
    li.rawSize = cast(uint) bytes.length;
    import std.zlib : compress;
    li.packed = (cast(const(ubyte)[]) compress(bytes, 9)).idup;
    auto lv = parseLevel(cast(const(char)[]) bytes, warning);
    foreach (ref t; lv.things) {
        if (t.kind == ThingKind.spawn)
            li.spawns ~= SpawnPoint([t.a.x, t.a.y + SPAWN_LIFT, t.a.z], cast(float)(t.yaw * PI / 180.0), t.team);
        else if (t.kind == ThingKind.pickup)
            li.items ~= Item(t.text);
    }
    return li;
}

/// A running vote (/bot add, /bot remove <name>): every human player gets the question; it passes as soon as
/// more than half of them said yes, fails when that can't happen any more or after VOTE_MS.
struct Vote {
    bool active;
    ubyte id;
    string action;                   // "bot add", "bot remove"
    string target;                   // the bot's name for "bot remove"
    long endsAt;
    ubyte[] voters;                  // the humans on the server when it started
    bool[ubyte] answers;             // voter -> yes
}

enum long VOTE_MS = 20_000;
static immutable string[] KNOWN_COMMANDS = ["bot"];

struct BotProc {
    import std.process : Pid;
    Pid pid;
    string name;
    long startedAt;
}

final class Client {
    ubyte id;
    Address addr;
    string addrKey;
    uint token;
    string name;
    ubyte color;
    long lastRecv;
    ReliableIn rin;
    ReliableOut rout;
    immutable(ubyte)[][] unreliable; // queued for the next DATA (PONGs)
    immutable(ubyte)[][] stuckBolts; // the newest BOLT_STUCK messages (as relayed), for players who join
    bool kick;                       // drop at the next tick (too many unacked messages)
    bool isBot;                      // a bot client the server started (JOIN flag bit 0)
    long mapSentAt = -100_000;       // last map download (one every few seconds at most)
    bool urgent;                     // has something to send now (reliable message, PONG, a fresh STATE)

    bool alive;
    int squad;                       // team in a team mode (1 / 2; 0 = free for all): picks the spawns
    float health = 0;
    ubyte spawnSeq;                  // 0 = never spawned; the first SPAWN is 1
    long respawnAt = -1;             // >= 0: respawn pending at this time
    bool hasState;
    ubyte[STATE_BODY_SIZE] state;
    uint stateTime;
    float[3] pos = [0, 0, 0];        // last known position
    int frags, deaths;
    long[] hitTimes;                 // accepted HIT times within the last second
}

string addrKeyOf(Address a) { return a.toAddrString() ~ ":" ~ a.toPortString(); }

void log(Args...)(string fmt, Args args) {
    import std.stdio : writeln;
    auto t = Clock.currTime();
    writeln(format("[%04d-%02d-%02d %02d:%02d:%02d.%03d] ", t.year, cast(int) t.month, t.day, t.hour, t.minute,
        t.second, t.fracSecs.total!"msecs"), format(fmt, args));
    stdout.flush();
}

enum SLOT_REUSE_MS = 5000;
enum STUCK_BOLTS_KEPT = 3;   // per player, like the clients' crossbow.persistent_bolts default

final class Server {
    long[] slotFreedAt;            // when each slot became free
    bool immediateStates = true;   // forward STATEs as they arrive (off: only in the 60 Hz snapshots)
    Rules rules;
    LevelInfo level;
    Socket sock;
    Client[] slots;
    Client[string] byAddr;
    Random rng;
    MonoTime start;

    bool matchOver;
    ubyte winner = NONE;
    long restartAt;

    // map rotation: every round lasts roundTimeMs (0 = until the frag limit), then the next level
    LevelInfo[] rotation;
    size_t levelIndex;
    long roundTimeMs;
    long roundEndAt = -1;

    // bots: while humans are on, bot processes (botCmd) keep the player count at minPlayers
    int minPlayers;
    string[] botCmd;                 // {name} and {port} are replaced
    ushort port;
    BotProc[] botProcs;
    long lastBotCheck, lastBotSpawn;
    size_t botNameIndex;
    int botDelta;                    // bots added (+) / removed (-) by votes, on top of minPlayers

    // chat commands (/bot ...): only the ones in `commands` (--commands, SERVER_COMMANDS), never on ranked servers
    string[] commands;
    bool ranked;
    Vote vote;
    ubyte voteSeq;

    this(LevelInfo level, Rules rules, ushort port, int maxPlayers) {
        this.level = level;
        this.rotation = [level];
        this.rules = rules;
        this.port = port;
        slots = new Client[maxPlayers];
        slotFreedAt = new long[maxPlayers];
        slotFreedAt[] = -SLOT_REUSE_MS - 1;
        rng = Random(unpredictableSeed);
        start = MonoTime.currTime;
        sock = new UdpSocket(AddressFamily.INET);
        sock.bind(new InternetAddress(InternetAddress.ADDR_ANY, port));
        sock.blocking = false;
    }

    long now() const { return (MonoTime.currTime - start).total!"msecs"; }

    // ------------------------------------------------------------------------------------- main loop

    /// Runs until `stop()` returns true. Receives without blocking and ticks at 60 Hz.
    void run(scope bool delegate() stop) {
        enum tickUs = 1_000_000 / 60;
        auto next = MonoTime.currTime;
        auto set = new SocketSet();
        ubyte[65536] buf;
        while (!stop()) {
            auto wait = next - MonoTime.currTime;
            if (wait > Duration.zero) {
                set.reset();
                set.add(sock);
                Socket.select(set, null, null, wait);
            }
            for (;;) {
                Address from;
                auto n = sock.receiveFrom(buf[], from);
                if (n == Socket.ERROR || n < 0) break; // would block (or an ICMP error on Linux)
                handlePacket(buf[0 .. n], from);
            }
            flushUrgent();
            auto t = MonoTime.currTime;
            if (t >= next) {
                tick();
                next += usecs(tickUs);
                if (t - next > msecs(100)) next = t; // fell far behind (suspended): do not burst
            }
        }
    }

    /// Sends BYE to every client.
    void shutdown() {
        foreach (c; slots) if (c !is null) sendBye(c);
        stopBots();
        log("server shutting down");
    }

    // ------------------------------------------------------------------------------------- sending

    void sendRaw(const(ubyte)[] pkt, Address to) {
        sock.sendTo(pkt, to);
    }

    void sendBye(Client c) {
        Writer w;
        w.header(Pk.bye);
        w.u32(c.token);
        sendRaw(w.buf, c.addr);
    }

    void send(Client c, immutable(ubyte)[] msg) {
        c.rout.push(msg);
        c.urgent = true;
        if (c.rout.pending.length > MAX_UNACKED) c.kick = true;
    }

    /// Queues a reliable message for every client except `except`.
    void broadcast(immutable(ubyte)[] msg, int except = -1) {
        foreach (c; slots) if (c !is null && c.id != except) send(c, msg);
    }

    /// Sends what can't wait for the next tick: reliable messages (hits, kills, shots), PONGs and, with
    /// `immediateStates`, other players' fresh STATEs. Saves up to one tick (16.7 ms) of latency.
    void flushUrgent() {
        foreach (c; slots) {
            if (c is null || !c.urgent) continue;
            c.urgent = false;
            size_t sent;
            // only messages never sent before; resends of unacked ones wait for the 60 Hz tick
            auto fresh = c.rout.unsent();
            sendRaw(buildData(c.token, c.rin.lastHandled, fresh, c.unreliable, sent), c.addr);
            c.rout.markSent(fresh, sent);
            c.unreliable = null;
        }
    }

    void tick() {
        auto t = now();
        // drops: kicked (reliable overflow) and timed out clients
        foreach (c; slots) {
            if (c is null) continue;
            if (c.kick) dropClient(c, "too many unacked reliable messages", true);
            else if (t - c.lastRecv > TIMEOUT_MS) dropClient(c, "timed out", true);
        }
        // respawns
        foreach (c; slots) if (c !is null && !c.alive && c.respawnAt >= 0 && t >= c.respawnAt) spawn(c);
        // items coming back
        foreach (i, ref it; level.items) {
            if (!it.available && t >= it.respawnAt) {
                it.available = true;
                broadcast(msgItem(cast(ushort) i, NONE));
            }
        }
        // the round's time is up: winner screen, then the next level
        if (!matchOver && roundEndAt >= 0 && t >= roundEndAt) endRound(bestPlayer(), INTERMISSION_MS);
        // match restart
        if (matchOver && t >= restartAt) restartMatch();
        if (t - lastBotCheck >= 1000) { lastBotCheck = t; manageBots(t); }
        if (vote.active) checkVote(t);
        // one DATA per client: unacked reliables + PONGs + SNAPSHOT
        foreach (c; slots) {
            if (c is null) continue;
            c.urgent = false;
            auto unrel = c.unreliable ~ snapshotFor(c, t);
            c.unreliable = null;
            size_t sent;
            sendRaw(buildData(c.token, c.rin.lastHandled, c.rout.pending, unrel, sent), c.addr);
            c.rout.markSent(c.rout.pending, sent);
        }
    }

    immutable(ubyte)[] snapshotFor(Client rc, long t) {
        Writer w;
        w.u8(Msg.snapshot);
        w.u32(cast(uint) t);
        auto nAt = w.length;
        w.u8(0);
        uint n = 0;
        foreach (c; slots) {
            if (c is null || c is rc || !c.hasState) continue;
            w.u8(c.id);
            w.u8(c.alive ? 1 : 0);
            w.f32(c.health);
            w.bytes(c.state[]);
            n++;
        }
        w.patchU8(nAt, n);
        return w.buf.idup;
    }

    // ------------------------------------------------------------------------------------- receiving

    void handlePacket(const(ubyte)[] data, Address from) {
        auto r = Reader(data);
        auto kind = r.header();
        if (!r.ok) return;
        auto key = addrKeyOf(from);
        auto pc = key in byAddr;
        Client c = pc ? *pc : null;
        switch (kind) {
        case Pk.connect: onConnect(r, from, key, c); break;
        case Pk.data:
            if (c is null) return;
            DataPacket p;
            if (!parseData(r, p) || p.token != c.token) return;
            c.lastRecv = now();
            c.rout.acked(p.ack);
            c.rin.receive(p.reliable, (const(ubyte)[] m) { if (slots[c.id] is c) onReliable(c, m); });
            foreach (m; p.unreliable) onUnreliable(c, m);
            break;
        case Pk.bye:
            if (c is null) return;
            if (r.u32() != c.token || !r.ok) return;
            dropClient(c, "left", false);
            break;
        default: break;
        }
    }

    void onConnect(ref Reader r, Address from, string key, Client existing) {
        if (existing !is null) { // the first ACCEPT may have been lost
            existing.lastRecv = now();
            sendAccept(existing);
            return;
        }
        auto ver = r.u16();
        auto name = r.str8();
        auto color = r.u8();
        if (!r.ok) return;
        ubyte flags = r.remaining >= 1 ? r.u8() : 0;   // bit 0: a bot (older clients leave it out)
        if (ver != PROTOCOL_VERSION) {
            sendReject(from, ver < PROTOCOL_VERSION
                ? format("Your game is older than this server (protocol %s, server %s) - get the newest build", ver, PROTOCOL_VERSION)
                : format("This server is older than your game (protocol %s, yours %s) - the server needs an update", PROTOCOL_VERSION, ver));
            return;
        }
        // prefer slots that have been free for a while, so in-flight messages about a player who just
        // left can't hit the newcomer
        int id = -1;
        foreach (i, s; slots) if (s is null && now() - slotFreedAt[i] > SLOT_REUSE_MS) { id = cast(int) i; break; }
        if (id < 0) foreach (i, s; slots) if (s is null) { id = cast(int) i; break; }
        if (id < 0) { sendReject(from, "server full"); return; }
        auto c = new Client;
        c.id = cast(ubyte) id;
        c.addr = from;
        c.addrKey = key;
        do c.token = uniform!uint(rng); while (c.token == 0);
        c.name = name.length ? name : "Player";
        c.color = color;
        c.isBot = (flags & 1) != 0;
        c.lastRecv = now();
        slots[id] = c;
        byAddr[key] = c;
        sendAccept(c);
        log("join: #%s \"%s\"%s from %s (%s/%s players)", c.id, c.name, c.isBot ? " (bot)" : "", key,
            playerCount(), slots.length);
        if (roundEndAt < 0 && roundTimeMs > 0) roundEndAt = now() + roundTimeMs;   // the first player starts the clock

        foreach (o; slots) if (o !is null) send(c, msgJoin(o)); // everyone, the new player included
        broadcast(msgJoin(c), c.id);
        send(c, msgScores());
        send(c, msgItems());
        send(c, msgMatch());
        foreach (o; slots) if (o !is null && o !is c) foreach (b; o.stuckBolts) send(c, b);
        spawn(c);
    }

    void sendAccept(Client c) {
        Writer w;
        w.header(Pk.accept);
        w.u8(c.id);
        w.u32(c.token);
        w.str8(level.name);
        w.u32(level.hash);
        w.str16(rules.json);
        sendRaw(w.buf, c.addr);
    }

    void sendReject(Address to, string reason) {
        Writer w;
        w.header(Pk.reject);
        w.str8(reason);
        sendRaw(w.buf, to);
        log("reject %s: %s", addrKeyOf(to), reason);
    }

    void dropClient(Client c, string why, bool sendByeToIt) {
        if (slots[c.id] !is c) return;
        if (sendByeToIt) sendBye(c);
        slots[c.id] = null;
        slotFreedAt[c.id] = now();
        byAddr.remove(c.addrKey);
        broadcast(msgLeave(c.id));
        log("leave: #%s \"%s\" (%s), frags %s deaths %s (%s/%s players)", c.id, c.name, why, c.frags, c.deaths,
            playerCount(), slots.length);
    }

    size_t playerCount() { size_t n; foreach (c; slots) if (c !is null) n++; return n; }

    Client player(uint id) { return id < slots.length ? slots[id] : null; }

    void onUnreliable(Client c, const(ubyte)[] m) {
        auto r = Reader(m);
        auto type = r.u8();
        switch (type) {
        case Msg.state:
            if (r.remaining < STATE_BODY_SIZE) return;
            auto body = m[1 .. 1 + STATE_BODY_SIZE];
            auto br = Reader(body);
            auto time = br.u32();
            auto seq = br.u8();
            auto pos = br.vec3();
            if (seq != c.spawnSeq) return; // left over from before a respawn
            if (!isFinite(pos[0]) || !isFinite(pos[1]) || !isFinite(pos[2])) return;
            if (c.hasState && cast(int)(time - c.stateTime) <= 0) return; // older than what we have
            c.state[] = body[];
            c.stateTime = time;
            c.hasState = true;
            c.pos = pos;
            if (immediateStates) {
                // forward at once as a snapshot with just this player
                Writer w;
                w.u8(Msg.snapshot);
                w.u32(cast(uint) now());
                w.u8(1);
                w.u8(c.id);
                w.u8(c.alive ? 1 : 0);
                w.f32(c.health);
                w.bytes(c.state[]);
                auto snap = w.buf.idup;
                foreach (o; slots) {
                    if (o is null || o is c) continue;
                    o.unreliable ~= snap;
                    o.urgent = true;
                }
            }
            break;
        case Msg.ping:
            auto t = r.u32();
            if (!r.ok) return;
            Writer w;
            w.u8(Msg.pong);
            w.u32(t);
            c.unreliable ~= w.buf.idup;
            c.urgent = true;
            break;
        default: break; // PONG and unknown types
        }
    }

    void onReliable(Client c, const(ubyte)[] m) {
        auto r = Reader(m);
        auto type = r.u8();
        switch (type) {
        case Msg.hit: {
            auto target = r.u8();
            auto dmg = r.f32();
            auto weapon = r.u8();
            auto head = r.u8();
            if (!r.ok) return;
            // rate limit: at most 60 HIT messages within any 1 s window, the excess is ignored
            auto t = now();
            size_t k = 0;
            while (k < c.hitTimes.length && t - c.hitTimes[k] >= 1000) k++;
            c.hitTimes = c.hitTimes[k .. $];
            if (c.hitTimes.length >= HITS_PER_SECOND) return;
            c.hitTimes ~= t;
            auto v = player(target);
            if (v is null || v is c || !c.alive || !v.alive) return;
            applyDamage(v, c.id, dmg, weapon, head ? 1 : 0);
            break;
        }
        case Msg.selfDamage: {
            auto attacker = r.u8();
            auto dmg = r.f32();
            auto weapon = r.u8();
            if (!r.ok || !c.alive) return;
            // a grenade still counts after its thrower died (posthumous frags, like Quake);
            // a thrower who left is nobody
            if (attacker != NONE && player(attacker) is null) attacker = NONE;
            applyDamage(c, attacker, dmg, weapon, 0);
            break;
        }
        case Msg.fire: {
            r.u8(); r.vec3();
            auto n = r.u8();
            foreach (i; 0 .. n) { r.vec3(); r.u8(); }
            if (r.ok) relay(c, Msg.sFire, m[1 .. r.pos]);
            break;
        }
        case Msg.grenade:
            r.u16(); r.vec3(); r.vec3(); r.f32();
            if (r.ok) relay(c, Msg.sGrenade, m[1 .. r.pos]);
            break;
        case Msg.explode:
            r.u16(); r.vec3();
            if (r.ok && r.remaining >= 1) r.u8();   // kind (0 grenade, 1 rocket); older clients leave it out
            if (r.ok) relay(c, Msg.sExplode, m[1 .. r.pos]);
            break;
        case Msg.rocket:
            r.u16(); r.vec3(); r.vec3();
            if (r.ok) relay(c, Msg.sRocket, m[1 .. r.pos]);
            break;
        case Msg.bolt:
            r.u16(); r.vec3(); r.vec3();
            if (r.ok) relay(c, Msg.sBolt, m[1 .. r.pos]);
            break;
        case Msg.saw:
            r.u16(); r.vec3(); r.vec3();
            if (r.ok) relay(c, Msg.sSaw, m[1 .. r.pos]);
            break;
        case Msg.boltStuck: {
            r.u16(); r.vec3(); r.vec3();
            if (!r.ok) break;
            relay(c, Msg.sBoltStuck, m[1 .. r.pos]);
            // remember the newest few so players who join later get the same ledges
            Writer w;
            w.u8(Msg.sBoltStuck); w.u8(c.id); w.bytes(m[1 .. r.pos]);
            c.stuckBolts ~= w.buf.idup;
            if (c.stuckBolts.length > STUCK_BOLTS_KEPT) c.stuckBolts = c.stuckBolts[$ - STUCK_BOLTS_KEPT .. $];
            break;
        }
        case Msg.pickup: {
            auto idx = r.u16();
            if (!r.ok || idx >= level.items.length || !c.alive || matchOver) return;
            auto it = &level.items[idx];
            if (!it.available) return;
            it.available = false;
            bool isHealth = it.kind == "health";
            it.respawnAt = now() + cast(long)((isHealth ? rules.healthRespawn : rules.pickupRespawn) * 1000);
            broadcast(msgItem(idx, c.id));
            if (isHealth) {
                c.health = min(rules.maxHealth, c.health + rules.healthAmount);
                Writer w;
                w.u8(Msg.health); w.u8(c.id); w.f32(c.health);
                broadcast(w.buf.idup);
            }
            break;
        }
        case Msg.chat: {
            auto text = r.str8();
            if (!r.ok) return;
            if (text.length > 1 && text[0] == '/') { command(c, text.idup); break; }
            Writer w;
            w.u8(Msg.sChat); w.u8(c.id); w.str8(text);
            broadcast(w.buf.idup);
            break;
        }
        case Msg.vote: {
            auto id = r.u8();
            auto yes = r.u8();
            if (!r.ok) return;
            if (vote.active && vote.id == id) castVote(c, yes != 0);
            break;
        }
        case Msg.name: {
            auto n = r.str8();
            if (!r.ok || n.length == 0) return;
            log("name: #%s \"%s\" -> \"%s\"", c.id, c.name, n);
            c.name = n.idup;
            Writer w;
            w.u8(Msg.sName); w.u8(c.id); w.str8(n);
            broadcast(w.buf.idup);
            break;
        }
        case Msg.mapRequest: {
            // a player lacks the level (or has another version): send the file in pieces, then ITEMS again
            // (its pickups are rebuilt with the level). Only levels of the rotation, never other files.
            auto want = r.str8();
            if (!r.ok) return;
            auto t = now();
            if (t - c.mapSentAt < 3000) return;
            foreach (ref l; rotation) {
                if (l.name != want) continue;
                c.mapSentAt = t;
                enum CHUNK = 1000;
                for (size_t off = 0; off < l.packed.length; off += CHUNK) {
                    auto part = l.packed[off .. min(off + CHUNK, l.packed.length)];
                    Writer w;
                    w.u8(Msg.sMapData); w.str8(l.name); w.u32(l.hash); w.u32(l.rawSize);
                    w.u32(cast(uint) l.packed.length); w.u32(cast(uint) off); w.u16(cast(uint) part.length);
                    w.bytes(part);
                    send(c, w.buf.idup);
                }
                if (l.name == level.name) send(c, msgItems());
                log("map download: #%s \"%s\" gets %s (%s bytes, %s packed)", c.id, c.name, l.name, l.rawSize,
                    l.packed.length);
                break;
            }
            break;
        }
        case Msg.respawnMe:
            if (c.alive) spawn(c); // stuck: respawn now
            else if (c.respawnAt < 0) spawn(c);
            // dead with a respawn pending: it happens when respawn_time is over
            break;
        default: break;
        }
    }

    void relay(Client c, ubyte type, const(ubyte)[] body) {
        Writer w;
        w.u8(type);
        w.u8(c.id);
        w.bytes(body);
        broadcast(w.buf.idup, c.id);
    }

    // ------------------------------------------------------------------------------------- rules

    void applyDamage(Client v, ubyte attacker, float dmg, ubyte weapon, ubyte head) {
        if (matchOver) return; // nobody gets hurt between MATCH over and the restart
        if (!isFinite(dmg)) return;
        dmg = max(0f, min(DAMAGE_CAP, dmg));
        if (weapon == WEAPON_WORLD) dmg = v.health; // falling out of the world is always fatal
        v.health = max(0f, v.health - dmg);
        Writer w;
        w.u8(Msg.damage); w.u8(v.id); w.u8(attacker); w.f32(dmg); w.f32(v.health); w.u8(weapon); w.u8(head);
        broadcast(w.buf.idup);
        if (v.health <= 0) kill(v, attacker, weapon);
    }

    void kill(Client v, ubyte killerId, ubyte weapon) {
        auto k = killerId == v.id ? null : player(killerId);
        v.alive = false;
        v.health = 0;
        v.deaths++;
        if (k !is null) k.frags++;
        else v.frags--;
        v.respawnAt = now() + cast(long)(rules.respawnTime * 1000);
        Writer w;
        w.u8(Msg.kill); w.u8(v.id); w.u8(killerId); w.u8(weapon);
        w.i16(k !is null ? k.frags : killerId == v.id ? v.frags : 0);
        w.i16(v.frags); w.i16(v.deaths);
        broadcast(w.buf.idup);
        broadcast(msgScores());
        if (k !is null) log("kill: #%s \"%s\" killed #%s \"%s\" (weapon %s), %s frags", k.id, k.name, v.id, v.name,
            weapon, k.frags);
        else log("kill: #%s \"%s\" died (weapon %s), %s frags", v.id, v.name, weapon, v.frags);
        if (k !is null && rules.fragLimit > 0 && k.frags >= rules.fragLimit && !matchOver)
            endRound(k, rotation.length > 1 ? INTERMISSION_MS : RESTART_DELAY_MS);
    }

    /// Spawns (or respawns) a player at the spawn point farthest from the living players, plus 0-8 m randomness.
    void spawn(Client c) {
        auto sp = pickSpawn(c);
        c.spawnSeq++;
        c.alive = true;
        c.health = rules.maxHealth;
        c.respawnAt = -1;
        c.hasState = false;
        c.pos = sp.pos;
        Writer w;
        w.u8(Msg.spawn); w.u8(c.id); w.u8(c.spawnSeq); w.vec3(sp.pos); w.f32(sp.yaw); w.f32(c.health);
        broadcast(w.buf.idup);
    }

    /// Free for all (squad 0) uses every spawn; in a team mode team 1 only spawns on team 1 spawns and team 2
    /// on team 2 spawns (a level without spawns for that team: every spawn).
    SpawnPoint pickSpawn(Client self) {
        bool own;
        if (self.squad != 0) foreach (ref s; level.spawns) if (s.team == self.squad) own = true;
        size_t best = 0;
        float bestScore = -1;
        foreach (i, ref s; level.spawns) {
            if (own && s.team != self.squad) continue;
            float d = float.infinity;
            foreach (o; slots) {
                if (o is null || o is self || !o.alive) continue;
                float dx = s.pos[0] - o.pos[0], dy = s.pos[1] - o.pos[1], dz = s.pos[2] - o.pos[2];
                d = min(d, sqrt(dx * dx + dy * dy + dz * dz));
            }
            if (d == float.infinity) d = 0;
            auto score = d + uniform(0f, SPAWN_RANDOM, rng);
            if (score > bestScore) { bestScore = score; best = i; }
        }
        return level.spawns[best];
    }

    /// Most frags (fewer deaths break a tie); null without players or when nobody scored.
    Client bestPlayer() {
        Client best;
        foreach (c; slots) {
            if (c is null) continue;
            if (best is null || c.frags > best.frags || (c.frags == best.frags && c.deaths < best.deaths)) best = c;
        }
        return best !is null && best.frags > 0 ? best : null;
    }

    /// The round is over (frag limit or time): `w` wins; the next round starts after `delayMs`, on the next
    /// level of the rotation.
    void endRound(Client w, long delayMs) {
        matchOver = true;
        winner = w !is null ? w.id : NONE;
        restartAt = now() + delayMs;
        broadcast(msgMatch());
        if (w !is null) log("round over: winner #%s \"%s\" with %s frags", w.id, w.name, w.frags);
        else log("round over: no players");
    }

    LevelInfo nextLevel() { return rotation[(levelIndex + 1) % rotation.length]; }

    void restartMatch() {
        if (rotation.length > 1) {
            // the next level: everyone loads it (LEVEL) before the spawns below arrive (same reliable stream)
            levelIndex = (levelIndex + 1) % rotation.length;
            level = rotation[levelIndex];
            level.items = level.items.dup;
            Writer w;
            w.u8(Msg.sLevel); w.str8(level.name); w.u32(level.hash);
            broadcast(w.buf.idup);
            log("level: %s (hash %08x, %s spawns, %s items)", level.name, level.hash, level.spawns.length,
                level.items.length);
        }
        roundEndAt = roundTimeMs > 0 && playerCount() > 0 ? now() + roundTimeMs : -1;
        matchOver = false;
        winner = NONE;
        foreach (ref it; level.items) it.available = true;
        foreach (c; slots) if (c !is null) { c.frags = 0; c.deaths = 0; c.alive = false; c.stuckBolts = null; }
        foreach (c; slots) if (c !is null) spawn(c);
        broadcast(msgScores());
        broadcast(msgItems());
        broadcast(msgMatch());
        log("match restarted");
    }

    // ------------------------------------------------------------------------------------- messages

    immutable(ubyte)[] msgJoin(Client c) {
        Writer w;
        w.u8(Msg.join); w.u8(c.id); w.str8(c.name); w.u8(c.color);
        return w.buf.idup;
    }

    immutable(ubyte)[] msgLeave(ubyte id) { return [Msg.leave, id]; }

    immutable(ubyte)[] msgItem(ushort idx, ubyte by) {
        Writer w;
        w.u8(Msg.item); w.u16(idx); w.u8(by);
        return w.buf.idup;
    }

    immutable(ubyte)[] msgScores() {
        Writer w;
        w.u8(Msg.scores);
        auto nAt = w.length;
        w.u8(0);
        uint n;
        foreach (c; slots) if (c !is null) { w.u8(c.id); w.i16(c.frags); w.i16(c.deaths); n++; }
        w.patchU8(nAt, n);
        return w.buf.idup;
    }

    immutable(ubyte)[] msgItems() {
        Writer w;
        w.u8(Msg.items);
        w.u16(cast(uint) level.items.length);
        foreach (ref it; level.items) w.u8(it.available ? 1 : 0);
        return w.buf.idup;
    }

    immutable(ubyte)[] msgMatch() {
        Writer w;
        w.u8(Msg.match);
        w.u8(matchOver ? 1 : 0);
        w.u8(matchOver ? winner : NONE);
        w.f32(matchOver ? max(0, restartAt - now()) / 1000f : 0f);
        // since the map rotation: seconds left in the round (0 = no time limit) and the next level
        w.f32(!matchOver && roundEndAt >= 0 ? max(0, roundEndAt - now()) / 1000f : 0f);
        w.str8(rotation.length > 1 ? nextLevel().name : level.name);
        return w.buf.idup;
    }

    // ------------------------------------------------------------------------------------- bots

    static immutable string[] BOT_NAMES = ["Rex", "Mia", "Ozzy", "Jinx", "Gus", "Nova", "Zed", "Ivy", "Moss",
        "Pip", "Bea", "Kit", "Ash", "Dot", "Fox", "Lou"];

    /// While at least one human plays, starts bot processes until there are minPlayers players, and drops
    /// bots when humans take their places. Without humans there are no bots (nothing to burn CPU for).
    void manageBots(long t) {
        import std.process : tryWait, kill;
        // forget processes that ended
        BotProc[] alive;
        foreach (ref b; botProcs) {
            auto r = tryWait(b.pid);
            if (r.terminated) log("bot process %s ended (%s)", b.name, r.status);
            else alive ~= b;
        }
        botProcs = alive;
        if (botCmd.length == 0) return;
        size_t humans, bots;
        foreach (c; slots) if (c !is null) { if (c.isBot) bots++; else humans++; }
        if (humans == 0) botDelta = 0;   // an empty server forgets the votes
        int base = max(0, minPlayers - cast(int) humans) + botDelta;
        size_t want = humans == 0 ? 0 : min(cast(size_t) max(0, base), slots.length > humans ? slots.length - humans : 0);
        // processes started but not joined yet count as coming
        size_t joinedProcs;
        foreach (ref b; botProcs) foreach (c; slots) if (c !is null && c.isBot && c.name == b.name) { joinedProcs++; break; }
        size_t coming = bots + (botProcs.length - min(botProcs.length, joinedProcs));
        if (coming < want && t - lastBotSpawn >= 1000) {
            lastBotSpawn = t;
            startBot();
        } else if (bots > want) {
            // the newest bot leaves
            Client last;
            foreach (c; slots) if (c !is null && c.isBot) last = c;
            if (last !is null) {
                foreach (ref b; botProcs) if (b.name == last.name) { try kill(b.pid); catch (Exception) {} }
                dropClient(last, "bot not needed", true);
            }
        } else if (want == 0) {
            foreach (ref b; botProcs) { try kill(b.pid); catch (Exception) {} }   // also ones still starting
        }
    }

    void startBot() {
        import std.process : spawnProcess, Config;
        import std.stdio : File;
        import std.array : replace;
        import std.conv : to;
        string pick;
        foreach (k; 0 .. BOT_NAMES.length) {
            auto n = botName(BOT_NAMES[(botNameIndex + k) % BOT_NAMES.length]);
            bool used;
            foreach (c; slots) if (c !is null && c.name == n) used = true;
            foreach (ref b; botProcs) if (b.name == n) used = true;
            if (!used) { pick = n; botNameIndex = (botNameIndex + k + 1) % BOT_NAMES.length; break; }
        }
        if (pick.length == 0) return;
        string[] args;
        foreach (a; botCmd) args ~= a.replace("{name}", pick).replace("{port}", to!string(port));
        try {
            auto devnull = File("/dev/null", "w");
            auto pid = spawnProcess(args, File("/dev/null", "r"), devnull, devnull, null, Config.none);
            botProcs ~= BotProc(pid, pick, now());
            log("bot process started: %s", pick);
        } catch (Exception e) {
            log("cannot start a bot (%s): %s", args.length ? args[0] : "?", e.msg);
            lastBotSpawn = now() + 30_000;   // don't retry every second
        }
    }

    // ------------------------------------------------------------------------------------- commands + votes

    /// A server line to one player (CHAT from NONE).
    void tell(Client c, string text) {
        Writer w;
        w.u8(Msg.sChat); w.u8(NONE); w.str8(text);
        send(c, w.buf.idup);
    }

    void tellAll(string text) {
        Writer w;
        w.u8(Msg.sChat); w.u8(NONE); w.str8(text);
        broadcast(w.buf.idup);
    }

    bool commandOn(string name) {
        import std.algorithm : canFind;
        return !ranked && commands.canFind(name);
    }

    /// A chat line starting with "/": /bot add, /bot remove <name>, /yes, /no, /help.
    void command(Client c, string text) {
        import std.array : split;
        import std.string : toLower, strip, join;
        if (c.isBot) return;
        auto words = text[1 .. $].strip.split;
        if (words.length == 0) return;
        auto cmd = words[0].toLower;
        if (cmd == "yes" || cmd == "no") {
            if (vote.active) castVote(c, cmd == "yes");
            else tell(c, "no vote is running");
            return;
        }
        if (cmd == "help") {
            if (ranked) tell(c, "ranked server: no commands");
            else if (commands.length == 0) tell(c, "this server has no commands");
            else tell(c, "commands: " ~ (commandOn("bot") ? "/bot add, /bot remove <name> (votes)" : ""));
            return;
        }
        if (!commandOn(cmd)) {
            tell(c, ranked ? "ranked server: no commands" : "/" ~ cmd ~ " is not on for this server");
            return;
        }
        if (cmd == "bot") {
            auto sub = words.length > 1 ? words[1].toLower : "";
            if (botCmd.length == 0) { tell(c, "this server can't start bots"); return; }
            if (sub == "add") {
                size_t used;
                foreach (o; slots) if (o !is null) used++;
                if (used >= slots.length) { tell(c, "the server is full"); return; }
                startVote(c, "bot add", "", "Add a bot?");
            } else if (sub == "remove" && words.length > 2) {
                auto want = words[2 .. $].join(" ").toLower;
                Client bot;
                foreach (o; slots) if (o !is null && o.isBot && plainName(o.name).toLower == want) bot = o;
                if (bot is null) { tell(c, "no bot called " ~ words[2 .. $].join(" ")); return; }
                startVote(c, "bot remove", bot.name, "Remove " ~ plainName(bot.name) ~ "?");
            } else {
                tell(c, "/bot add  or  /bot remove <name>");
            }
        }
    }

    void startVote(Client by, string action, string target, string question) {
        if (vote.active) { tell(by, "a vote is already running"); return; }
        vote = Vote.init;
        vote.active = true;
        vote.id = ++voteSeq;
        vote.action = action;
        vote.target = target;
        vote.endsAt = now() + VOTE_MS;
        foreach (o; slots) if (o !is null && !o.isBot) vote.voters ~= o.id;
        log("vote #%s by #%s \"%s\": %s%s (%s voters)", vote.id, by.id, by.name, action,
            target.length ? " " ~ plainName(target) : "", vote.voters.length);
        Writer w;
        w.u8(Msg.sVote); w.u8(vote.id); w.u8(by.id); w.str8(question); w.u8(cast(ubyte)(VOTE_MS / 1000));
        broadcast(w.buf.idup);
        vote.answers[by.id] = true;   // asking is a yes
        checkVote(now());
    }

    void castVote(Client c, bool yes) {
        import std.algorithm : canFind;
        if (!vote.voters.canFind(c.id) || (c.id in vote.answers)) return;
        vote.answers[c.id] = yes;
        checkVote(now());
    }

    /// Passes when more than half of the voters (still here) said yes; fails when that can't happen any more,
    /// or when the time is up.
    void checkVote(long t) {
        ubyte[] here;
        foreach (id; vote.voters) if (id < slots.length && slots[id] !is null) here ~= id;
        vote.voters = here;
        size_t yes, no;
        foreach (id; here) if (auto a = id in vote.answers) { if (*a) yes++; else no++; }
        size_t need = here.length / 2 + 1;
        bool passed = yes >= need;
        bool failed = !passed && (here.length == 0 || no > here.length - need || t >= vote.endsAt);
        if (!passed && !failed) return;
        vote.active = false;
        Writer w;
        w.u8(Msg.sVoteEnd); w.u8(vote.id); w.u8(passed ? 1 : 0); w.u8(cast(ubyte) yes); w.u8(cast(ubyte) no);
        broadcast(w.buf.idup);
        log("vote #%s %s (%s yes, %s no of %s)", vote.id, passed ? "passed" : "failed", yes, no, here.length);
        if (passed) runVote();
    }

    void runVote() {
        import std.process : kill;
        if (vote.action == "bot add") {
            botDelta = min(botDelta + 1, cast(int) slots.length);
            lastBotSpawn = 0;
            lastBotCheck = 0;   // start it at the next tick
            tellAll("vote passed: a bot joins");
        } else if (vote.action == "bot remove") {
            Client bot;
            foreach (o; slots) if (o !is null && o.isBot && o.name == vote.target) bot = o;
            if (bot is null) { tellAll("vote passed, but the bot is gone already"); return; }
            botDelta = max(botDelta - 1, -cast(int) slots.length);
            foreach (ref b; botProcs) if (b.name == bot.name) { try kill(b.pid); catch (Exception) {} }
            tellAll("vote passed: " ~ plainName(bot.name) ~ " leaves");
            dropClient(bot, "voted out", true);
        }
    }

    /// A name without BBCode tags and without the " (bot)" mark: "Rex".
    static string plainName(string n) {
        import std.string : strip, endsWith;
        string o;
        bool tag;
        foreach (ch; n) {
            if (ch == '[') tag = true;
            else if (ch == ']') tag = false;
            else if (!tag) o ~= ch;
        }
        o = o.strip;
        if (o.endsWith("(bot)")) o = o[0 .. $ - 5].strip;
        return o;
    }

    /// The name a bot joins with (exactly what the client sends: already clean BBCode).
    static string botName(string n) { return "[color=#c2c3c7]" ~ n ~ "[/color] [color=#5f574f](bot)[/color]"; }

    void stopBots() {
        import std.process : kill, wait;
        foreach (ref b; botProcs) { try { kill(b.pid); wait(b.pid); } catch (Exception) {} }
        botProcs = null;
    }
}
