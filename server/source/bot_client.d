/// paper_bot: protocol test client for paper_server (dub configuration "client").
///
///   paper_bot --port 27500 --level ../levels/arena_01.level --rules rules.json   runs the full scenario, exit 1 on failure
///   paper_bot --port 27500 --idle 10 [--name Bob] [--loss 0.3]                   connects, logs messages, idles
module bot_client;

import std.socket;
import std.stdio : writeln, writefln, stderr, stdout;
import std.format : format;
import std.random : Random, uniform01, unpredictableSeed;
import std.algorithm : canFind, filter, count, map;
import std.array : array;
import std.math : abs;
import std.conv : to;
import core.time : MonoTime, msecs;
import core.thread : Thread;

import protocol;

class TestFailure : Exception { this(string m) { super(m); } }

void check(bool cond, lazy string what) {
    if (!cond) throw new TestFailure(what);
}

void ok(Args...)(string fmt, Args a) { writeln("  ok  ", format(fmt, a)); stdout.flush(); }

MonoTime t0;
long nowMs() { return (MonoTime.currTime - t0).total!"msecs"; }

struct Received { long at; immutable(ubyte)[] msg; }

struct SnapEntry { ubyte id, alive; float health; uint time; ubyte spawnSeq; float[3] pos; }

final class Bot {
    string name;
    ubyte color;
    Socket sock;
    Address server;
    double recvLoss, sendLoss;
    Random rng;
    size_t dropped, received;

    bool accepted, rejected, bye;
    int acceptCount;
    string rejectReason;
    ubyte id;
    uint token;
    string levelName;
    uint levelHash;
    string rulesJson;

    ReliableIn rin;
    ReliableOut rout;
    Received[] log;                 // every reliable message handled, in order
    immutable(ubyte)[][] unrelOut;  // queued unreliable messages (PING)
    uint[] pongs;
    SnapEntry[ubyte] snap;          // newest SNAPSHOT
    size_t snapshots;
    bool silent;                    // stop sending (timeout test)

    ubyte spawnSeq;
    float[3] pos = [0, 0, 0];
    long lastConnect = -1000;

    this(string name, ubyte color, ushort port, double recvLoss = 0, double sendLoss = 0) {
        this.name = name;
        this.color = color;
        this.recvLoss = recvLoss;
        this.sendLoss = sendLoss;
        rng = Random(unpredictableSeed);
        server = new InternetAddress("127.0.0.1", port);
        sock = new UdpSocket(AddressFamily.INET);
        sock.blocking = false;
    }

    void rawSend(const(ubyte)[] pkt) {
        if (sendLoss > 0 && uniform01(rng) < sendLoss) return;
        sock.sendTo(pkt, server);
    }

    void sendConnect(ushort ver = PROTOCOL_VERSION) {
        Writer w;
        w.header(Pk.connect);
        w.u16(ver);
        w.str8(name);
        w.u8(color);
        rawSend(w.buf);
        lastConnect = nowMs();
    }

    void sendBye() {
        Writer w;
        w.header(Pk.bye);
        w.u32(token);
        sock.sendTo(w.buf, server); // never "lost", so the test is deterministic
    }

    void reliable(immutable(ubyte)[] m) { rout.push(m); }

    /// Receives everything pending; resends CONNECT every 250 ms until answered; sends DATA when `sendNow`.
    void pump(bool sendNow) {
        ubyte[65536] buf;
        for (;;) {
            Address from;
            auto n = sock.receiveFrom(buf[], from);
            if (n == Socket.ERROR || n <= 0) break;
            received++;
            if (recvLoss > 0 && uniform01(rng) < recvLoss) { dropped++; continue; }
            handle(buf[0 .. n]);
        }
        if (silent) return;
        if (!accepted && !rejected && nowMs() - lastConnect >= 250) sendConnect();
        if (accepted && sendNow && !bye) sendData();
    }

    void sendData() {
        Writer s;
        s.u8(Msg.state);
        s.u32(cast(uint) nowMs());
        s.u8(spawnSeq);
        s.vec3(pos);
        s.vec3([0, 0, 0]);
        s.f32(0); s.f32(0);
        s.u8(2); s.u8(0); s.f32(0);
        auto unrel = unrelOut ~ s.buf.idup;
        unrelOut = null;
        size_t sent;
        rawSend(buildData(token, rin.lastHandled, rout.pending, unrel, sent));
    }

    void handle(const(ubyte)[] data) {
        auto r = Reader(data);
        auto kind = r.header();
        if (!r.ok) return;
        switch (kind) {
        case Pk.accept:
            auto nid = r.u8();
            auto ntok = r.u32();
            auto lname = r.str8();
            auto lhash = r.u32();
            auto rules = r.str16();
            check(r.ok && r.atEnd, name ~ ": malformed ACCEPT");
            if (accepted) check(nid == id && ntok == token, name ~ ": repeated ACCEPT differs");
            id = nid; token = ntok; levelName = lname; levelHash = lhash; rulesJson = rules;
            accepted = true;
            acceptCount++;
            break;
        case Pk.reject:
            rejectReason = r.str8();
            rejected = true;
            break;
        case Pk.bye:
            if (r.u32() == token) bye = true;
            break;
        case Pk.data:
            if (!accepted) return; // our ACCEPT was lost; CONNECT is resent and answered again
            DataPacket p;
            check(parseData(r, p) && r.atEnd, name ~ ": malformed DATA");
            check(p.token == token, name ~ ": DATA with the wrong token");
            rout.acked(p.ack);
            rin.receive(p.reliable, (const(ubyte)[] m) { onReliable(m); });
            foreach (m; p.unreliable) onUnreliable(m);
            break;
        default:
            throw new TestFailure(format("%s: unknown packet kind %s", name, kind));
        }
    }

    void onReliable(const(ubyte)[] m) {
        check(m.length > 0, name ~ ": empty reliable message");
        log ~= Received(nowMs(), m.idup);
        auto r = Reader(m);
        if (r.u8() == Msg.spawn) {
            auto pid = r.u8();
            auto seq = r.u8();
            auto p = r.vec3();
            if (pid == id) { spawnSeq = seq; pos = p; }
        }
    }

    void onUnreliable(const(ubyte)[] m) {
        auto r = Reader(m);
        auto type = r.u8();
        if (type == Msg.snapshot) {
            r.u32();
            auto n = r.u8();
            SnapEntry[ubyte] s;
            foreach (i; 0 .. n) {
                SnapEntry e;
                e.id = r.u8(); e.alive = r.u8(); e.health = r.f32();
                e.time = r.u32(); e.spawnSeq = r.u8(); e.pos = r.vec3();
                r.vec3(); r.f32(); r.f32(); r.u8(); r.u8(); r.f32();
                s[e.id] = e;
            }
            check(r.ok && r.atEnd, name ~ ": malformed SNAPSHOT");
            check((id in s) is null, name ~ ": SNAPSHOT contains the receiver itself");
            snap = s;
            snapshots++;
        } else if (type == Msg.pong) {
            pongs ~= r.u32();
        } else throw new TestFailure(format("%s: unexpected unreliable type %s", name, type));
    }

    /// Reliable messages of one type (optionally from index `from` of the log).
    immutable(ubyte)[][] of(ubyte type, size_t from = 0) {
        return log[from .. $].filter!(x => x.msg[0] == type).map!(x => x.msg).array;
    }
}

Bot[] bots;

/// Runs all bots (sending DATA at 60 Hz) until `cond` holds; fails after `timeoutMs`.
void waitFor(scope bool delegate() cond, long timeoutMs, string what) {
    auto end = nowMs() + timeoutMs;
    static long nextSend;
    for (;;) {
        bool send = nowMs() >= nextSend;
        if (send) nextSend = nowMs() + 16;
        foreach (b; bots) b.pump(send);
        if (cond()) return;
        if (nowMs() > end) throw new TestFailure("timed out waiting for: " ~ what);
        Thread.sleep(1.msecs);
    }
}

void runFor(long ms) { auto end = nowMs() + ms; waitFor(() => nowMs() >= end, ms + 1000, "time"); }

// --------------------------------------------------------------------------------- message builders / decoders

immutable(ubyte)[] hit(ubyte target, float dmg, ubyte weapon, ubyte head) {
    Writer w; w.u8(Msg.hit); w.u8(target); w.f32(dmg); w.u8(weapon); w.u8(head); return w.buf.idup;
}
immutable(ubyte)[] selfDamage(ubyte attacker, float dmg, ubyte weapon) {
    Writer w; w.u8(Msg.selfDamage); w.u8(attacker); w.f32(dmg); w.u8(weapon); return w.buf.idup;
}
immutable(ubyte)[] pickup(ushort item) { Writer w; w.u8(Msg.pickup); w.u16(item); return w.buf.idup; }
immutable(ubyte)[] chat(string s) { Writer w; w.u8(Msg.chat); w.str8(s); return w.buf.idup; }

struct Damage { ubyte victim, attacker; float amount, after; ubyte weapon, head; }
Damage damageOf(const(ubyte)[] m) {
    auto r = Reader(m[1 .. $]);
    Damage d = Damage(r.u8(), r.u8(), r.f32(), r.f32(), r.u8(), r.u8());
    check(r.ok && r.atEnd, "malformed DAMAGE");
    return d;
}
struct Kill { ubyte victim, killer, weapon; short killerFrags, victimFrags, victimDeaths; }
Kill killOf(const(ubyte)[] m) {
    auto r = Reader(m[1 .. $]);
    Kill k = Kill(r.u8(), r.u8(), r.u8(), r.i16(), r.i16(), r.i16());
    check(r.ok && r.atEnd, "malformed KILL");
    return k;
}
struct Spawn { ubyte id, seq; float[3] pos; float yaw, health; }
Spawn spawnOf(const(ubyte)[] m) {
    auto r = Reader(m[1 .. $]);
    Spawn s;
    s.id = r.u8(); s.seq = r.u8(); s.pos = r.vec3(); s.yaw = r.f32(); s.health = r.f32();
    check(r.ok && r.atEnd, "malformed SPAWN");
    return s;
}
struct Score { ubyte id; short frags, deaths; }
Score[] scoresOf(const(ubyte)[] m) {
    auto r = Reader(m[1 .. $]);
    Score[] s;
    foreach (i; 0 .. r.u8()) s ~= Score(r.u8(), r.i16(), r.i16());
    check(r.ok && r.atEnd, "malformed SCORES");
    return s;
}
struct ItemMsg { ushort item; ubyte by; }
ItemMsg itemOf(const(ubyte)[] m) {
    auto r = Reader(m[1 .. $]);
    auto i = ItemMsg(r.u16(), r.u8());
    check(r.ok && r.atEnd, "malformed ITEM");
    return i;
}
struct Match { ubyte state, winner; float seconds, roundLeft; string next; }
Match matchOf(const(ubyte)[] m) {
    auto r = Reader(m[1 .. $]);
    auto x = Match(r.u8(), r.u8(), r.f32(), r.f32(), r.str8());
    check(r.ok && r.atEnd, "malformed MATCH");
    return x;
}
ubyte[] itemsOf(const(ubyte)[] m) {
    auto r = Reader(m[1 .. $]);
    auto n = r.u16();
    auto b = r.bytes(n).dup;
    check(r.ok && r.atEnd, "malformed ITEMS");
    return b;
}
string chatOf(const(ubyte)[] m, out ubyte from) {
    auto r = Reader(m[1 .. $]);
    from = r.u8();
    auto s = r.str8();
    check(r.ok && r.atEnd, "malformed CHAT");
    return s;
}

short fragsOf(Score[] s, ubyte id) { foreach (x; s) if (x.id == id) return x.frags; throw new TestFailure("id missing in SCORES"); }
short deathsOf(Score[] s, ubyte id) { foreach (x; s) if (x.id == id) return x.deaths; throw new TestFailure("id missing in SCORES"); }

/// Index of the first message in `b.log` (from `start`) whose type is `type` and that satisfies `pred`, or -1.
long findMsg(Bot b, size_t start, ubyte type, scope bool delegate(const(ubyte)[]) pred = null) {
    foreach (i; start .. b.log.length)
        if (b.log[i].msg[0] == type && (pred is null || pred(b.log[i].msg))) return cast(long) i;
    return -1;
}

/// Waits for a message on bot `b`, returns its log index.
size_t expectMsg(Bot b, size_t start, ubyte type, scope bool delegate(const(ubyte)[]) pred, long timeoutMs, string what) {
    long idx = -1;
    waitFor(() { idx = findMsg(b, start, type, pred); return idx >= 0; }, timeoutMs, b.name ~ ": " ~ what);
    return cast(size_t) idx;
}

// --------------------------------------------------------------------------------- scenario

void scenario(ushort port, string levelPath, string rulesPath, double loss) {
    import std.file : read, readText;
    import paper.levelfile : fnv1a;
    auto levelHash = fnv1a(cast(ubyte[]) read(levelPath));
    auto rulesText = readText(rulesPath);
    enum float maxHealth = 100;   // the scenario's rules file must use these values
    enum long respawnMs = 1000;
    enum long healthRespawnMs = 2000;

    writeln("[1] REJECT on a wrong protocol version");
    auto old = new Bot("Old", 0, port);
    bots = [old];
    old.sendConnect(1);
    waitFor(() => old.rejected, 2000, "REJECT");
    check(old.rejectReason.canFind("older than this server"), "REJECT says the game is too old");
    ok("REJECT \"%s\"", old.rejectReason);
    auto future = new Bot("Future", 0, port);
    bots = [old, future];
    future.sendConnect(99);
    waitFor(() => future.rejected, 2000, "REJECT");
    check(future.rejectReason.canFind("server needs an update"), "REJECT says the server is too old");
    ok("REJECT \"%s\"", future.rejectReason);

    writefln("[2] connect A (lossless) and B (drops %.0f%% of received and sent datagrams)", loss * 100);
    auto a = new Bot("Alice", 3, port);
    auto b = new Bot("Bob", 5, port, loss, loss);
    bots = [a];
    waitFor(() => a.accepted, 2000, "A ACCEPT");
    check(a.levelName == "arena_01", "level name " ~ a.levelName);
    check(a.levelHash == levelHash, format("level hash %08x, file %08x", a.levelHash, levelHash));
    check(a.rulesJson == rulesText, "rules JSON differs from the file");
    ok("ACCEPT id %s, level %s, hash %08x, rules %s bytes", a.id, a.levelName, a.levelHash, a.rulesJson.length);
    a.sendConnect();
    waitFor(() => a.acceptCount == 2, 2000, "second ACCEPT");
    ok("repeated CONNECT gets the same ACCEPT");
    bots = [a, b];
    waitFor(() => b.accepted, 5000, "B ACCEPT");
    check(a.id != b.id, "same id");
    // B's join sequence
    waitFor(() => b.of(Msg.spawn).length >= 1, 5000, "B SPAWN");
    auto types = b.log.map!(x => cast(int) x.msg[0]).array;
    check(types[0 .. 6] == [30, 30, 40, 43, 39, 34], // JOIN JOIN SCORES ITEMS MATCH SPAWN
        format("B join sequence %s", types));
    auto joins = b.of(Msg.join);
    check(joins[0][1] == a.id && joins[1][1] == b.id, "B JOIN order");
    {
        auto r = Reader(joins[1][1 .. $]);
        r.u8();
        check(r.str8() == "Bob" && r.u8() == 5, "B JOIN name/color");
    }
    auto items0 = itemsOf(b.of(Msg.items)[0]);
    // as many items as the level has pickup lines, all available
    import paper.levelfile : parseLevel;
    string lerr;
    auto pickupCount = parseLevel(cast(const(char)[]) read(levelPath), lerr).pickupIndices().length;
    check(items0.length == pickupCount && items0.canFind!(x => x != 1) == false,
        format("ITEMS on join (%s, level has %s pickups)", items0.length, pickupCount));
    auto m0 = matchOf(b.of(Msg.match)[0]);
    check(m0.state == 0 && m0.winner == NONE, "MATCH on join");
    auto sb = spawnOf(b.of(Msg.spawn)[0]);
    check(sb.id == b.id && sb.seq == 1 && sb.health == maxHealth, "B first SPAWN");
    check(abs(sb.pos[1] - 0.05f) < 1e-4, "spawn y = 0.05");
    ok("B got JOIN x2, SCORES, ITEMS (%s available), MATCH playing, SPAWN seq 1 at (%.1f %.2f %.1f) yaw %.3f", items0.length,
        sb.pos[0], sb.pos[1], sb.pos[2], sb.yaw);
    auto aj = expectMsg(a, 0, Msg.join, m => m[1] == b.id, 2000, "JOIN of B");
    expectMsg(a, aj, Msg.spawn, m => m[1] == b.id, 2000, "SPAWN of B");
    auto sa = spawnOf(a.of(Msg.spawn)[0]);
    check(sa.id == a.id && sa.seq == 1, "A first SPAWN");
    ok("A got JOIN and SPAWN of B");
    size_t aBase = aj + 1;                                  // A's log index right after B's JOIN
    size_t bBase = findMsg(b, 0, Msg.match) + 1;            // B's log index after its join-only messages

    writeln("[3] STATE exchange");
    waitFor(() => (b.id in a.snap) !is null && (a.id in b.snap) !is null, 3000, "each other in SNAPSHOT");
    auto ea = b.snap[a.id], eb = a.snap[b.id];
    check(ea.spawnSeq == 1 && ea.alive == 1 && ea.health == maxHealth && ea.pos == a.pos, "A in B's SNAPSHOT");
    check(eb.spawnSeq == 1 && eb.alive == 1 && eb.pos == b.pos, "B in A's SNAPSHOT");
    a.unrelOut ~= (){ Writer w; w.u8(Msg.ping); w.u32(4242); return w.buf.idup; }();
    waitFor(() => a.pongs.canFind(4242), 2000, "PONG");
    ok("A sees B and B sees A in SNAPSHOT (alive, health, spawn_seq, pos); PING -> PONG");

    writeln("[4] HIT rate limit (100 zero damage HITs in one burst)");
    auto aMark = a.log.length;
    foreach (i; 0 .. 100) a.reliable(hit(b.id, 0, 0, 0));
    waitFor(() => a.rout.pending.length == 0, 3000, "burst acked");
    runFor(300);
    auto zero = a.of(Msg.damage, aMark).length;
    check(zero == 60, format("%s DAMAGE messages for 100 HITs, expected 60", zero));
    ok("60 of 100 HITs applied");
    runFor(1100); // let the 1 s window pass

    writeln("[5] A kills B with HITs");
    aMark = a.log.length;
    auto bMark = b.log.length;
    a.reliable(hit(b.id, 30, 1, 0));
    a.reliable(hit(b.id, 30, 1, 1));
    a.reliable(hit(b.id, -5, 1, 0));  // clamped to 0
    a.reliable(hit(b.id, 30, 1, 0));
    a.reliable(hit(b.id, 30, 1, 0));
    a.reliable(hit(a.id, 30, 1, 0));  // self: ignored
    a.reliable(hit(77, 30, 1, 0));    // nobody: ignored
    auto ka = expectMsg(a, aMark, Msg.kill, null, 3000, "KILL");
    auto killAt = a.log[ka].at;
    auto dm = a.of(Msg.damage, aMark).map!(m => damageOf(m)).array;
    check(dm.length == 5, format("%s DAMAGE", dm.length));
    check(dm.map!(d => d.after).array == [70f, 40, 40, 10, 0], format("health after %s", dm.map!(d => d.after)));
    check(dm[1].head == 1 && dm[2].amount == 0 && dm[0].attacker == a.id && dm[0].victim == b.id && dm[0].weapon == 1,
        "DAMAGE fields");
    auto k = killOf(a.log[ka].msg);
    check(k == Kill(b.id, a.id, 1, 1, 0, 1), format("KILL %s", k));
    auto sc = expectMsg(a, ka, Msg.scores, null, 2000, "SCORES after KILL");
    auto scores = scoresOf(a.log[sc].msg);
    check(fragsOf(scores, a.id) == 1 && deathsOf(scores, b.id) == 1 && fragsOf(scores, b.id) == 0, "SCORES values");
    ok("DAMAGE x5 (70 40 40 10 0, clamp, head flag), KILL %s, SCORES A 1 frag / B 1 death", k);
    a.reliable(hit(b.id, 30, 1, 0)); // B is dead: ignored
    auto sp = expectMsg(a, ka, Msg.spawn, m => m[1] == b.id, 3000, "B respawn");
    auto spawnAt = a.log[sp].at;
    auto s2 = spawnOf(a.log[sp].msg);
    check(s2.seq == 2 && s2.health == maxHealth, "respawn seq/health");
    check(spawnAt - killAt >= respawnMs - 50, format("respawn after %s ms", spawnAt - killAt));
    check(a.of(Msg.damage, aMark).length == 5, "HIT on a dead player was applied");
    expectMsg(b, bMark, Msg.kill, null, 5000, "KILL on B");
    waitFor(() => b.spawnSeq == 2, 5000, "B SPAWN seq 2");
    waitFor(() => (b.id in a.snap) !is null && a.snap[b.id].spawnSeq == 2, 3000, "B's new STATE");
    ok("B respawned %s ms after KILL with spawn_seq 2; HIT on dead B ignored", spawnAt - killAt);

    writeln("[6] pickups");
    aMark = a.log.length;
    bMark = b.log.length;
    b.reliable(hit(a.id, 25, 0, 0));
    b.reliable(hit(a.id, 25, 0, 0));
    expectMsg(a, aMark, Msg.damage, m => damageOf(m).after == 50, 3000, "A at 50 health");
    a.reliable(pickup(5)); // health
    auto ia = expectMsg(a, aMark, Msg.item, m => itemOf(m) == ItemMsg(5, a.id), 3000, "ITEM 5 by A");
    auto takenAt = a.log[ia].at;
    expectMsg(a, aMark, Msg.health, (m) { auto r = Reader(m[1 .. $]); return r.u8() == a.id && r.f32() == 75; },
        2000, "HEALTH 75");
    expectMsg(b, bMark, Msg.item, m => itemOf(m) == ItemMsg(5, a.id), 5000, "ITEM 5 by A on B");
    expectMsg(b, bMark, Msg.health, m => m[1] == a.id, 5000, "HEALTH on B");
    b.reliable(pickup(5)); // taken: ignored
    b.reliable(pickup(0)); // sniper
    b.reliable(pickup(999)); // no such item
    expectMsg(a, aMark, Msg.item, m => itemOf(m) == ItemMsg(0, b.id), 5000, "ITEM 0 by B");
    expectMsg(b, bMark, Msg.item, m => itemOf(m) == ItemMsg(0, b.id), 5000, "ITEM 0 by B on B");
    auto back = expectMsg(a, aMark, Msg.item, m => itemOf(m) == ItemMsg(5, NONE), 4000, "ITEM 5 available again");
    auto backAfter = a.log[back].at - takenAt;
    check(backAfter >= healthRespawnMs - 50, format("health item back after %s ms", backAfter));
    expectMsg(b, bMark, Msg.item, m => itemOf(m) == ItemMsg(5, NONE), 4000, "ITEM 5 available again on B");
    check(a.of(Msg.item, aMark).filter!(m => itemOf(m).by == b.id && itemOf(m).item == 5).empty, "second pickup won");
    check(a.of(Msg.health, aMark).length == 1, "HEALTH for a weapon pickup");
    ok("ITEM 5 by A + HEALTH 75 on both, second PICKUP ignored, ITEM 0 by B without HEALTH, ITEM 5 back after %s ms",
        backAfter);

    writeln("[7] SELF_DAMAGE suicide (falling out of the world, 1000 damage)");
    aMark = a.log.length;
    b.reliable(selfDamage(NONE, 1000, 5));
    auto ks = expectMsg(a, aMark, Msg.kill, null, 5000, "suicide KILL");
    auto d7 = damageOf(a.of(Msg.damage, aMark)[0]);
    // world damage (weapon 5) is always fatal: the whole remaining health, whatever max health is
    check(d7.amount > 0 && d7.amount <= 400 && d7.attacker == NONE && d7.victim == b.id, format("DAMAGE %s", d7));
    auto k7 = killOf(a.log[ks].msg);
    check(k7 == Kill(b.id, NONE, 5, 0, -1, 2), format("KILL %s", k7));
    waitFor(() => b.spawnSeq == 3, 5000, "B SPAWN seq 3");
    ok("world damage fatal (%s), KILL %s, respawn seq 3", d7.amount, k7);

    writeln("[7b] FIRE, GRENADE, EXPLODE relay");
    aMark = a.log.length;
    bMark = b.log.length;
    Writer fw;
    fw.u8(Msg.fire); fw.u8(2); fw.vec3([1, 2, 3]); fw.u8(2);
    fw.vec3([4, 5, 6]); fw.u8(1); fw.vec3([7, 8, 9]); fw.u8(2);
    Writer gw;
    gw.u8(Msg.grenade); gw.u16(7); gw.vec3([1, 1, 1]); gw.vec3([0, 5, -3]); gw.f32(2.5f);
    Writer ew;
    ew.u8(Msg.explode); ew.u16(7); ew.vec3([3, 0, 3]);
    a.reliable(fw.buf.idup); a.reliable(gw.buf.idup); a.reliable(ew.buf.idup);
    auto ex = expectMsg(b, bMark, Msg.sExplode, null, 5000, "EXPLODE relay");
    auto rel = b.log[bMark .. ex + 1].map!(x => x.msg).filter!(m => m[0] >= 36 && m[0] <= 38).array;
    check(rel.length == 3, "relay count");
    foreach (i, w; [fw, gw, ew])
        check(rel[i][0] == w.buf[0] + 24 && rel[i][1] == a.id && rel[i][2 .. $] == w.buf[1 .. $], "relay body");
    runFor(200);
    check(a.log[aMark .. $].filter!(x => x.msg[0] >= 36 && x.msg[0] <= 38).empty, "relay echoed to the sender");
    ok("B got FIRE/GRENADE/EXPLODE with shooter id and the same body, A got none back");

    writeln("[8] 150 CHAT messages (more than one DATA packet)");
    aMark = a.log.length;
    bMark = b.log.length;
    foreach (i; 0 .. 150) a.reliable(chat(format("chat message %03d", i)));
    waitFor(() => a.of(Msg.sChat, aMark).length >= 150 && b.of(Msg.sChat, bMark).length >= 150, 10000, "chats");
    foreach (bot; [a, b]) {
        auto cs = bot.of(Msg.sChat, bot is a ? aMark : bMark);
        check(cs.length == 150, format("%s got %s chats", bot.name, cs.length));
        foreach (i, m; cs) {
            ubyte from;
            check(chatOf(m, from) == format("chat message %03d", i) && from == a.id, bot.name ~ ": chat order");
        }
    }
    ok("both got all 150 chats exactly once and in order");

    writeln("[9] frag limit (3) and match restart");
    aMark = a.log.length;
    bMark = b.log.length;
    waitFor(() => (b.id in a.snap) !is null && a.snap[b.id].spawnSeq == 3, 3000, "B alive");
    a.reliable(hit(b.id, 1000, 3, 1));
    expectMsg(a, aMark, Msg.kill, null, 3000, "2nd frag");
    waitFor(() => b.spawnSeq == 4, 5000, "B SPAWN seq 4");
    a.reliable(hit(b.id, 1000, 3, 1));
    auto mo = expectMsg(a, aMark, Msg.match, m => m[1] == 1, 5000, "MATCH over");
    auto overAt = a.log[mo].at;
    auto m1 = matchOf(a.log[mo].msg);
    check(m1.winner == a.id && m1.seconds > 15.9 && m1.seconds <= 16, format("MATCH %s", m1));   // winner screen + replays
    expectMsg(b, bMark, Msg.match, m => m[1] == 1, 5000, "MATCH over on B");
    ok("MATCH over, winner A, %.2f s", m1.seconds);
    auto mp = expectMsg(a, mo, Msg.match, m => m[1] == 0, 19000, "MATCH playing");
    auto restartAfter = a.log[mp].at - overAt;
    check(restartAfter >= 15950, format("restart after %s ms", restartAfter));
    // restart sequence on A: SPAWN A, SPAWN B (any order), SCORES zero, ITEMS all available, MATCH playing
    auto seg = a.log[mo + 1 .. mp + 1].map!(x => x.msg).array;
    auto rs = seg.filter!(m => m[0] == Msg.scores).array;
    check(rs.length >= 1, "no SCORES on restart");
    foreach (s; scoresOf(rs[$ - 1])) check(s.frags == 0 && s.deaths == 0, "scores not reset");
    auto ri = seg.filter!(m => m[0] == Msg.items).array;
    check(ri.length == 1 && !itemsOf(ri[0]).canFind!(x => x != 1), "ITEMS on restart");
    check(seg.length >= 5 && seg[$ - 5][0] == Msg.spawn && seg[$ - 4][0] == Msg.spawn, "two SPAWNs on restart");
    check(seg[$ - 5][1] != seg[$ - 4][1], "restart SPAWNs for different players");
    check(seg[$ - 3][0] == Msg.scores && seg[$ - 2][0] == Msg.items && seg[$ - 1][0] == Msg.match, "restart order");
    expectMsg(b, bMark, Msg.match, m => m[1] == 0, 8000, "MATCH playing on B");
    ok("restart after %s ms: SPAWN x2, SCORES all 0, ITEMS all available, MATCH playing", restartAfter);

    writeln("[10] reliable stream check (B lost packets)");
    runFor(300);
    // every message that went to everyone must be identical, in the same order, on A and on B
    static immutable ubyte[] common = [Msg.damage, Msg.kill, Msg.spawn, Msg.item, Msg.match, Msg.scores, Msg.sChat,
        Msg.health, Msg.items];
    auto sa_ = a.log[aBase .. $].filter!(x => common.canFind(x.msg[0])).map!(x => x.msg).array;
    auto sb_ = b.log[bBase .. $].filter!(x => common.canFind(x.msg[0])).map!(x => x.msg).array;
    check(sa_ == sb_, format("streams differ: A %s messages, B %s", sa_.length, sb_.length));
    check(b.rin.lastHandled == b.log.length && a.rin.lastHandled == a.log.length, "seq count mismatch");
    ok("A and B handled the same %s broadcast messages in the same order; B dropped %s of %s datagrams (%.1f%%)",
        sa_.length, b.dropped, b.received, 100.0 * b.dropped / b.received);

    writeln("[11] BYE and timeout");
    aMark = a.log.length;
    b.sendBye();
    bots = [a];
    expectMsg(a, aMark, Msg.leave, m => m[1] == b.id, 2000, "LEAVE of B");
    ok("BYE -> LEAVE");
    auto c = new Bot("Carl", 1, port);
    bots = [a, c];
    waitFor(() => c.accepted, 2000, "C ACCEPT");
    auto cj = expectMsg(a, aMark, Msg.join, m => m[1] == c.id, 2000, "JOIN of C"); // C reuses B's id
    c.silent = true;
    auto silentAt = nowMs();
    auto lc = expectMsg(a, cj, Msg.leave, m => m[1] == c.id, 8000, "LEAVE of C");
    check(a.log[lc].at - silentAt >= 4900, "dropped too early");
    waitFor(() => c.bye, 1000, "BYE to the timed out client");
    ok("silent client dropped after %s ms with BYE", a.log[lc].at - silentAt);
    a.sendBye();
}

int main(string[] args) {
    import std.getopt;
    t0 = MonoTime.currTime;
    ushort port = DEFAULT_PORT;
    string level = "../levels/arena_01.level", rules;
    double loss = 0.3;
    int idle = 0;
    string name = "Bot";
    getopt(args, "port", &port, "level", &level, "rules", &rules, "loss", &loss, "idle", &idle, "name", &name);
    if (idle > 0) {
        auto b = new Bot(name, 0, port, loss, 0);
        bots = [b];
        size_t seen;
        waitFor(() {
            foreach (m; b.log[seen .. $]) writefln("%6d ms  type %s  %(%02x %)", m.at, m.msg[0], m.msg);
            seen = b.log.length;
            return nowMs() > idle * 1000L;
        }, idle * 1000L + 1000, "idle");
        b.sendBye();
        return 0;
    }
    if (rules.length == 0) { stderr.writeln("--rules is required for the scenario"); return 2; }
    try {
        scenario(port, level, rules, loss);
    } catch (TestFailure e) {
        writeln("FAIL: ", e.msg);
        return 1;
    }
    writeln("PASS");
    return 0;
}
