class_name NetClient
extends Node
## UDP connection to a Paper Arena server (docs/net_protocol.md): connect handshake, the reliable
## channel (every unacked message rides along in each DATA packet until acked), unreliable messages,
## ping. Game logic lives in NetGame; this only moves bytes.

signal accepted
signal failed(reason: String)
signal message(type: int, buf: StreamPeerBuffer)

const MAGIC := 0x31504150
const VERSION := 2   # must match PROTOCOL_VERSION in server/source/protocol.d (docs/net_protocol.md)
const MAX_PACKET := 1200
const K_CONNECT := 1
const K_ACCEPT := 2
const K_REJECT := 3
const K_DATA := 4
const K_BYE := 5
const M_PING := 52
const M_PONG := 53

enum Status { IDLE, CONNECTING, CONNECTED, CLOSED }

var status := Status.IDLE
var my_id := -1
var token := 0
var level_name := ""
var level_hash := 0
var rules_json := "{}"
var rtt_ms := -1.0
var host := ""
var port := 27500

var _udp := PacketPeerUDP.new()
var _name := "Player"
var _color := 0
var _connect_t := 0.0
var _connect_tries := 0
var _out: Array = []          # [seq, PackedByteArray] not yet acked by the server
var _next_seq := 1
var _handled := 0             # last reliable seq from the server we handled
var _unreliable: Array[PackedByteArray] = []
var _dirty := false
var _last_recv_ms := 0
var _ping_t := 0.0
var _keepalive_t := 0.0


static func now_ms() -> int:
	return Time.get_ticks_msec() & 0xFFFFFFFF


func connect_to(p_host: String, p_port: int, player_name: String, color: int) -> void:
	host = p_host
	port = p_port
	_name = PlayerName.clean(player_name)   # 24 visible letters; the BBCode tags do not count
	_color = color
	var ip := p_host if p_host.is_valid_ip_address() else IP.resolve_hostname(p_host, IP.TYPE_IPV4)
	if ip == "":
		_fail("Can't find the server " + p_host)
		return
	var err := _udp.connect_to_host(ip, p_port)
	if err != OK:
		_fail("Can't open a socket (%s)" % error_string(err))
		return
	status = Status.CONNECTING
	_connect_t = 0.0
	_connect_tries = 0


func close() -> void:
	if status == Status.CONNECTED:
		var b := _header(K_BYE)
		b.put_u32(token)
		for k in 3:
			_udp.put_packet(b.data_array)
	status = Status.CLOSED
	_udp.close()


func _fail(reason: String) -> void:
	status = Status.CLOSED
	_udp.close()
	failed.emit(reason)


# --------------------------------------------------------------------------- sending

static func buffer() -> StreamPeerBuffer:
	var b := StreamPeerBuffer.new()
	b.big_endian = false
	return b


static func put_str8(b: StreamPeerBuffer, s: String) -> void:
	var bytes := s.to_utf8_buffer()
	if bytes.size() > 255:
		bytes = bytes.slice(0, 255)
	b.put_u8(bytes.size())
	b.put_data(bytes)


static func put_vec3(b: StreamPeerBuffer, v: Vector3) -> void:
	b.put_float(v.x)
	b.put_float(v.y)
	b.put_float(v.z)


static func get_vec3(b: StreamPeerBuffer) -> Vector3:
	var x := b.get_float()
	var y := b.get_float()
	return Vector3(x, y, b.get_float())


static func get_str8(b: StreamPeerBuffer) -> String:
	var n := b.get_u8()
	return b.get_utf8_string(n) if n > 0 else ""


static func get_str16(b: StreamPeerBuffer) -> String:
	var n := b.get_u16()
	return b.get_utf8_string(n) if n > 0 else ""


func _header(kind: int) -> StreamPeerBuffer:
	var b := buffer()
	b.put_u32(MAGIC)
	b.put_u8(kind)
	return b


## Queues a reliable message (first byte = type). It goes out at the end of this frame and is resent
## in every packet until the server acks it.
func send_reliable(msg: PackedByteArray) -> void:
	_out.append([_next_seq, msg])
	_next_seq += 1
	_dirty = true


func send_unreliable(msg: PackedByteArray) -> void:
	_unreliable.append(msg)
	_dirty = true


func _flush() -> void:
	_dirty = false
	if status != Status.CONNECTED:
		_unreliable.clear()
		return
	var b := _header(K_DATA)
	b.put_u32(token)
	b.put_u32(_handled)
	var count_pos := b.get_position()
	b.put_u8(0)
	var n := 0
	for m in _out:
		var bytes: PackedByteArray = m[1]
		if n > 0 and b.get_size() + 6 + bytes.size() > MAX_PACKET:
			break
		b.put_u32(m[0])
		b.put_u16(bytes.size())
		b.put_data(bytes)
		n += 1
		if n == 255:
			break
	var end := b.get_position()
	b.seek(count_pos)
	b.put_u8(n)
	b.seek(end)
	var u_count := mini(_unreliable.size(), 255)
	b.put_u8(u_count)
	for k in u_count:
		b.put_u16(_unreliable[k].size())
		b.put_data(_unreliable[k])
	_unreliable.clear()
	_udp.put_packet(b.data_array)


# --------------------------------------------------------------------------- tick

func _physics_process(delta: float) -> void:
	_receive()
	match status:
		Status.CONNECTING:
			_connect_t -= delta
			if _connect_t <= 0.0:
				_connect_t = 0.25
				_connect_tries += 1
				if _connect_tries > 40:
					_fail("No answer from %s:%d" % [host, port])
					return
				var b := _header(K_CONNECT)
				b.put_u16(VERSION)
				put_str8(b, _name)
				b.put_u8(_color)
				b.put_u8(1 if "--net-bot" in OS.get_cmdline_user_args() else 0)   # flags: bit 0 = a bot
				_udp.put_packet(b.data_array)
		Status.CONNECTED:
			if Time.get_ticks_msec() - _last_recv_ms > 5000:
				_fail("Lost the connection to the server")
				return
			# at least 60 packets a second, also while dead: they carry our acks
			_keepalive_t -= delta
			if _keepalive_t <= 0.0:
				_keepalive_t += 1.0 / 60.0
				if _keepalive_t < 0.0:
					_keepalive_t = 0.0
				_dirty = true
			_ping_t -= delta
			if _ping_t <= 0.0:
				_ping_t = 1.0
				var p := buffer()
				p.put_u8(M_PING)
				p.put_u32(now_ms())
				send_unreliable(p.data_array)


func _process(_delta: float) -> void:
	_receive()   # also every rendered frame: a packet is used the moment it is here
	if _dirty:
		_flush()


## Sends what is queued right now (the game calls this after queueing its state).
func flush_now() -> void:
	_flush()


func _receive() -> void:
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		if pkt.size() < 5:
			continue
		var b := buffer()
		b.data_array = pkt
		if b.get_u32() != MAGIC:
			continue
		var kind := b.get_u8()
		match kind:
			K_ACCEPT:
				if status != Status.CONNECTING:
					continue
				my_id = b.get_u8()
				token = b.get_u32()
				level_name = get_str8(b)
				level_hash = b.get_u32()
				rules_json = get_str16(b)
				status = Status.CONNECTED
				_last_recv_ms = Time.get_ticks_msec()
				accepted.emit()
			K_REJECT:
				if status == Status.CONNECTING:
					_fail(get_str8(b))
			K_BYE:
				if status == Status.CONNECTED:
					_fail("The server closed the connection")
			K_DATA:
				if status == Status.CONNECTED:
					_read_data(b)


func _read_data(b: StreamPeerBuffer) -> void:
	if b.get_u32() != token:
		return
	_last_recv_ms = Time.get_ticks_msec()
	var ack := b.get_u32()
	while not _out.is_empty() and _out[0][0] <= ack:
		_out.pop_front()
	var n := b.get_u8()
	for k in n:
		var seq := b.get_u32()
		var length := b.get_u16()
		var start := b.get_position()
		if seq == _handled + 1:
			_handled = seq
			_dispatch(_slice(b, start, length))
			if status != Status.CONNECTED:
				return
		b.seek(start + length)
	var u := b.get_u8()
	for k in u:
		var length := b.get_u16()
		var start := b.get_position()
		_dispatch(_slice(b, start, length))
		if status != Status.CONNECTED:
			return
		b.seek(start + length)


static func _slice(b: StreamPeerBuffer, start: int, length: int) -> StreamPeerBuffer:
	var m := buffer()
	m.data_array = b.data_array.slice(start, start + length)
	return m


func _dispatch(m: StreamPeerBuffer) -> void:
	if m.get_size() < 1:
		return
	var type := m.get_u8()
	if type == M_PONG:
		var sent := m.get_u32()
		var r := float((now_ms() - sent) & 0xFFFFFFFF)
		rtt_ms = r if rtt_ms < 0.0 else lerpf(rtt_ms, r, 0.25)
		return
	if type == M_PING:
		var p := buffer()
		p.put_u8(M_PONG)
		p.put_u32(m.get_u32())
		send_unreliable(p.data_array)
		return
	message.emit(type, m)
