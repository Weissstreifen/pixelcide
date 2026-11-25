/// Wire format of the Paper Arena network protocol (docs/net_protocol.md, version 1).
/// Little endian packet writer and a bounds checked reader, shared by the server and the test client.
module protocol;

enum uint MAGIC = 0x31504150; // "PAP1"
/// Bump on every change old clients or servers can't handle (they are refused at CONNECT).
/// 1: first version. 2: map rotation (LEVEL, MATCH round fields), saw blades, the JOIN bot flag.
/// 3: map download (MAP_REQUEST / MAP_DATA).
enum ushort PROTOCOL_VERSION = 3;
enum ushort DEFAULT_PORT = 27500;
enum size_t RELIABLE_BUDGET = 1200; // header + reliable entries of a DATA packet
enum ubyte NONE = 255;              // "no player" in id fields
enum size_t STATE_BODY_SIZE = 43;   // STATE without the type byte

/// Packet kinds (u8 after the magic).
enum Pk : ubyte { connect = 1, accept = 2, reject = 3, data = 4, bye = 5 }

/// Message types (first u8 of every message inside DATA).
enum Msg : ubyte {
    // client -> server, reliable
    hit = 10, selfDamage = 11, fire = 12, grenade = 13, explode = 14, pickup = 15, chat = 16, respawnMe = 17, rocket = 18, bolt = 19, boltStuck = 20, name = 21, saw = 22, mapRequest = 23, vote = 24,
    // server -> client, reliable
    join = 30, leave = 31, damage = 32, kill = 33, spawn = 34, item = 35, sFire = 36, sGrenade = 37,
    sExplode = 38, match = 39, scores = 40, sChat = 41, health = 42, items = 43, sRocket = 44, sBolt = 45, sBoltStuck = 46, sName = 47, sSaw = 48, sLevel = 49, sMapData = 54, sVote = 55, sVoteEnd = 56,
    // unreliable
    state = 50, snapshot = 51, ping = 52, pong = 53,
}

struct Writer {
    ubyte[] buf;

    void u8(uint v) { buf ~= cast(ubyte) v; }
    void u16(uint v) { buf ~= cast(ubyte) v; buf ~= cast(ubyte)(v >> 8); }
    void i16(int v) { u16(cast(ushort) cast(short) v); }
    void u32(uint v) { foreach (i; 0 .. 4) buf ~= cast(ubyte)(v >> (8 * i)); }
    void f32(float v) { u32(*cast(uint*) &v); }
    void vec3(const float[3] v) { foreach (c; v) f32(c); }
    void bytes(const(ubyte)[] b) { buf ~= b; }
    /// u8 length + bytes. Longer strings are cut to 255 bytes.
    void str8(const(char)[] s) { if (s.length > 255) s = s[0 .. 255]; u8(cast(uint) s.length); buf ~= cast(const(ubyte)[]) s; }
    /// u16 length + bytes. Longer strings are cut to 65535 bytes.
    void str16(const(char)[] s) { if (s.length > 65535) s = s[0 .. 65535]; u16(cast(uint) s.length); buf ~= cast(const(ubyte)[]) s; }
    /// Packet header: magic + kind.
    void header(Pk kind) { u32(MAGIC); u8(kind); }
    size_t length() const { return buf.length; }
    /// Overwrites a u8 written earlier (used for counts that are known only at the end).
    void patchU8(size_t at, uint v) { buf[at] = cast(ubyte) v; }
}

/// Reads little endian values. Reading past the end yields zeros and clears `ok`, so a caller can parse a whole
/// message and check `ok` once at the end.
struct Reader {
    const(ubyte)[] data;
    size_t pos;
    bool ok = true;

    this(const(ubyte)[] d) { data = d; }

    size_t remaining() const { return pos <= data.length ? data.length - pos : 0; }
    bool atEnd() const { return pos >= data.length; }

    private bool need(size_t n) {
        if (!ok || data.length - pos < n) { ok = false; pos = data.length; return false; }
        return true;
    }
    ubyte u8() { if (!need(1)) return 0; return data[pos++]; }
    ushort u16() {
        if (!need(2)) return 0;
        ushort v = cast(ushort)(data[pos] | (data[pos + 1] << 8));
        pos += 2;
        return v;
    }
    short i16() { return cast(short) u16(); }
    uint u32() {
        if (!need(4)) return 0;
        uint v = data[pos] | (data[pos + 1] << 8) | (data[pos + 2] << 16) | (cast(uint) data[pos + 3] << 24);
        pos += 4;
        return v;
    }
    float f32() { uint u = u32(); return *cast(float*) &u; }
    float[3] vec3() { float[3] v; foreach (ref c; v) c = f32(); return v; }
    const(ubyte)[] bytes(size_t n) {
        if (!need(n)) return null;
        auto r = data[pos .. pos + n];
        pos += n;
        return r;
    }
    string str8() { auto n = u8(); return cast(string) bytes(n).idup; }
    string str16() { auto n = u16(); return cast(string) bytes(n).idup; }
    /// Checks magic and returns the packet kind, or 0 if this is not a Paper Arena packet.
    ubyte header() {
        if (u32() != MAGIC) { ok = false; return 0; }
        auto k = u8();
        return ok ? k : 0;
    }
}

/// One reliable message waiting for its ack.
struct Reliable { uint seq; immutable(ubyte)[] msg; }

/// Size of a reliable entry inside DATA: u32 seq + u16 len + message.
size_t reliableEntrySize(size_t msgLen) { return 4 + 2 + msgLen; }

/// Builds a DATA packet: the oldest unacked reliable messages that fit into RELIABLE_BUDGET bytes (always at least
/// one, so an oversized message is never stuck), then all unreliable messages.
ubyte[] buildData(uint token, uint ack, const(Reliable)[] pending, const(immutable(ubyte)[])[] unreliable,
                  out size_t reliableSent) {
    Writer w;
    w.header(Pk.data);
    w.u32(token);
    w.u32(ack);
    auto countAt = w.length;
    w.u8(0);
    size_t n = 0;
    foreach (ref r; pending) {
        if (n == 255) break;
        if (n > 0 && w.length + reliableEntrySize(r.msg.length) > RELIABLE_BUDGET) break;
        if (r.msg.length > ushort.max) break; // cannot be encoded; never produced by this code
        w.u32(r.seq);
        w.u16(cast(uint) r.msg.length);
        w.bytes(r.msg);
        n++;
    }
    w.patchU8(countAt, cast(uint) n);
    reliableSent = n;
    auto ucAt = w.length;
    w.u8(0);
    size_t u = 0;
    foreach (m; unreliable) {
        if (u == 255) break;
        // keep packets below the usual MTU: a dropped unreliable message is replaced by a newer one
        if (u > 0 && w.length + 2 + m.length > UNRELIABLE_LIMIT) break;
        w.u16(cast(uint) m.length);
        w.bytes(m);
        u++;
    }
    w.patchU8(ucAt, cast(uint) u);
    return w.buf;
}

/// A parsed DATA packet (slices point into the received datagram).
struct DataPacket {
    uint token, ack;
    Reliable[] reliable;            // msg slices are only valid while the datagram buffer is
    const(ubyte)[][] unreliable;
}

/// Parses the part of a DATA packet after the header. Returns false on a malformed packet.
bool parseData(ref Reader r, out DataPacket p) {
    p.token = r.u32();
    p.ack = r.u32();
    auto rc = r.u8();
    foreach (i; 0 .. rc) {
        auto seq = r.u32();
        auto len = r.u16();
        auto b = r.bytes(len);
        if (!r.ok) return false;
        p.reliable ~= Reliable(seq, cast(immutable(ubyte)[]) b);
    }
    auto uc = r.u8();
    foreach (i; 0 .. uc) {
        auto len = r.u16();
        auto b = r.bytes(len);
        if (!r.ok) return false;
        p.unreliable ~= b;
    }
    return r.ok;
}

/// Tracks the receive side of the reliable channel: hands out messages exactly once and in order.
struct ReliableIn {
    uint lastHandled; // also the ack we send back

    /// Calls `handle` for every message of the packet that is next in order.
    void receive(const(Reliable)[] msgs, scope void delegate(const(ubyte)[] msg) handle) {
        foreach (ref m; msgs) {
            if (m.seq != lastHandled + 1) continue;
            lastHandled++;
            handle(m.msg);
        }
    }
}

/// Packets stop taking unreliable messages at this size (header and reliable part included).
enum UNRELIABLE_LIMIT = 1400;

/// Send side of the reliable channel.
struct ReliableOut {
    uint nextSeq = 1;
    Reliable[] pending;
    uint sentUpTo;   // highest seq sent at least once

    /// The pending messages that were never sent (for urgent packets: resends wait for the tick).
    const(Reliable)[] unsent() const {
        size_t k = 0;
        while (k < pending.length && cast(int)(pending[k].seq - sentUpTo) <= 0) k++;
        return pending[k .. $];
    }

    /// Call after building a packet from `list`, which put `n` of its messages in.
    void markSent(const(Reliable)[] list, size_t n) {
        if (n > 0 && cast(int)(list[n - 1].seq - sentUpTo) > 0) sentUpTo = list[n - 1].seq;
    }

    void push(immutable(ubyte)[] msg) { pending ~= Reliable(nextSeq++, msg); }
    /// Drops everything the other side has acked (wrap-aware: seq <= ack).
    void acked(uint ack) {
        size_t k = 0;
        while (k < pending.length && cast(int)(pending[k].seq - ack) <= 0) k++;
        if (k) pending = pending[k .. $].dup;
    }
}

// ------------------------------------------------------------------------------------------- unit tests

unittest { // primitive round trip, little endian layout
    Writer w;
    w.header(Pk.data);
    w.u8(200); w.u16(0xBEEF); w.i16(-2); w.u32(0xDEADBEEF); w.f32(1.5f); w.vec3([1, -2, 3.25f]);
    w.str8("héllo"); w.str16("{}");
    assert(w.buf[0 .. 5] == [0x50, 0x41, 0x50, 0x31, 4]); // "PAP1" + kind
    assert(w.buf[6 .. 8] == [0xEF, 0xBE]);
    auto r = Reader(w.buf);
    assert(r.header() == Pk.data);
    assert(r.u8() == 200 && r.u16() == 0xBEEF && r.i16() == -2 && r.u32() == 0xDEADBEEF);
    assert(r.f32() == 1.5f);
    assert(r.vec3() == [1, -2, 3.25f]);
    assert(r.str8() == "héllo" && r.str16() == "{}");
    assert(r.ok && r.atEnd);
}

unittest { // reading past the end clears ok and returns zeros
    ubyte[] d = [1, 2, 3];
    auto r = Reader(d);
    assert(r.u16() == 0x0201);
    assert(r.u32() == 0 && !r.ok);
    assert(r.u8() == 0 && !r.ok);
    auto r2 = Reader([0x50, 0x41, 0x50, 0x32, 1]);
    assert(r2.header() == 0); // wrong magic
    auto r3 = Reader([5, 'a', 'b']); // str8 longer than the data
    r3.str8();
    assert(!r3.ok);
}

unittest { // str8 truncates at 255 bytes
    Writer w;
    char[300] s = 'x';
    w.str8(s[]);
    assert(w.buf.length == 256 && w.buf[0] == 255);
}

unittest { // DATA build/parse and the 1200 byte budget
    ReliableOut o;
    foreach (i; 0 .. 30) o.push(new immutable(ubyte)[](100)); // 30 x 106 bytes, does not fit
    immutable(ubyte)[] snap = [Msg.snapshot, 1, 2, 3];
    size_t sent;
    auto pkt = buildData(77, 5, o.pending, [snap], sent);
    assert(sent == 11); // 5 + 4 + 4 + 1 + 11 * 106 = 1180, a 12th would be 1286
    auto r = Reader(pkt);
    assert(r.header() == Pk.data);
    DataPacket p;
    assert(parseData(r, p));
    assert(p.token == 77 && p.ack == 5);
    assert(p.reliable.length == 11 && p.reliable[0].seq == 1 && p.reliable[10].seq == 11);
    assert(p.unreliable.length == 1 && p.unreliable[0] == snap);
    o.acked(11);
    assert(o.pending.length == 19 && o.pending[0].seq == 12);
    o.acked(3); // stale ack changes nothing
    assert(o.pending.length == 19);
    // a message bigger than the budget is still sent on its own
    ReliableOut big;
    big.push(new immutable(ubyte)[](3000));
    big.push(new immutable(ubyte)[](10));
    pkt = buildData(1, 0, big.pending, [], sent);
    assert(sent == 1);
    // truncated packet is rejected
    r = Reader(pkt[0 .. 100]);
    r.header();
    assert(!parseData(r, p));
}

unittest { // in-order delivery, exactly once
    ReliableIn rin;
    ubyte[] got;
    void h(const(ubyte)[] m) { got ~= m[0]; }
    immutable(ubyte)[] m(ubyte v) { return [v]; }
    rin.receive([Reliable(2, m(2))], &h);                    // gap: ignored
    rin.receive([Reliable(1, m(1)), Reliable(2, m(2))], &h);
    rin.receive([Reliable(1, m(1)), Reliable(2, m(2)), Reliable(3, m(3))], &h); // resend
    assert(got == [1, 2, 3] && rin.lastHandled == 3);
}
