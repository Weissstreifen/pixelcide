class_name PlayerName
extends RefCounted
## Player names (and chat text) with BBCode for colors and effects:
##   [color=#ff004d]Red[/color]  [rainbow]Rainbow[/rainbow]  [wave]Wave[/wave]  [b]bold[/b] ...
## Only harmless tags pass (colors, bold / italic / underline and the text effects); any other "[" is shown
## as a plain bracket, so nobody can put images, links or giant text into a name.

const MAX_VISIBLE := 24     # letters you see
const MAX_MARKUP := 240     # bytes with the tags (the network sends up to 255)
const ALLOWED := "^\\[/?(b|i|u|s|color(=#?[a-zA-Z0-9]{1,16})?|rainbow( [a-z]+=[0-9.]+)*|wave( [a-z]+=[0-9.]+)*" + \
	"|shake( [a-z]+=[0-9.]+)*|pulse( [a-z]+=[#a-zA-Z0-9.]+)*|tornado( [a-z]+=[0-9.]+)*|fade( [a-z]+=[0-9.]+)*)\\]"

static var _tag: RegEx


static func _re() -> RegEx:
	if _tag == null:
		_tag = RegEx.create_from_string(ALLOWED)
	return _tag


## A name / chat line ready for a RichTextLabel: allowed tags kept, other brackets escaped,
## at most `max_visible` visible letters.
static func clean(text: String, max_visible := MAX_VISIBLE) -> String:
	var out := ""
	var visible := 0
	var i := 0
	var re := _re()
	var open: Array[String] = []   # tags still open (closed at the end, so they don't color what follows)
	text = text.replace("\n", " ").replace("\r", " ")
	while i < text.length():
		var c := text[i]
		if c == "[":
			var m := re.search(text.substr(i, 80))
			if m:
				var tag := m.get_string()
				var tag_name := tag.trim_prefix("[").trim_prefix("/").trim_suffix("]").split("=")[0].split(" ")[0]
				if tag.begins_with("[/"):
					if not open.has(tag_name):
						i += tag.length()
						continue   # a close without an open: drop it
					open.erase(tag_name)
				else:
					open.append(tag_name)
				out += tag
				i += tag.length()
				continue
			out += "[lb]"
		elif c == "]":
			out += "[rb]"
		else:
			out += c
		visible += 1
		i += 1
		if visible >= max_visible:
			break
	for k in range(open.size() - 1, -1, -1):
		out += "[/%s]" % open[k]
	if out.to_utf8_buffer().size() > MAX_MARKUP:
		return esc(plain(out).substr(0, max_visible))
	return out


## The visible text only (logs, places without BBCode).
static func plain(text: String) -> String:
	var re := RegEx.create_from_string("\\[/?[a-zA-Z]+[^\\]]*\\]")
	var t := text.replace("[lb]", "\u0001").replace("[rb]", "\u0002")
	t = re.sub(t, "", true)
	return t.replace("\u0001", "[").replace("\u0002", "]").strip_edges()


## Plain text for a RichTextLabel (brackets escaped).
static func esc(text: String) -> String:
	var out := ""
	for c in text:
		out += "[lb]" if c == "[" else ("[rb]" if c == "]" else c)
	return out


## Appends BBCode `text` to a RichTextLabel; {icon:NAME} becomes the sprite assets/sprites/killfeed_NAME.png
## (kill feed icons, drawn in Aseprite; hot reloaded like every sprite) at `height` pixels.
static func append_rich(rtl: RichTextLabel, text: String, height := 24) -> void:
	var re := RegEx.create_from_string("\\{icon:([a-z_0-9]+)\\}")
	var at := 0
	for m in re.search_all(text):
		rtl.append_text(text.substr(at, m.get_start() - at))
		var sprite := "killfeed_" + m.get_string(1)
		if Tiles.exists(sprite):
			var tex := Tiles.texture(sprite)
			rtl.add_image(tex, int(height * float(tex.get_width()) / tex.get_height()), height)
		else:
			rtl.append_text(esc("[" + m.get_string(1) + "]"))
		at = m.get_end()
	rtl.append_text(text.substr(at))
