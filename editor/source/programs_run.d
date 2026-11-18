/// Runs Godot: Play level (the game on the level) and Bake nav (the nav baker of the game, then the nav is read again).
module programs_run;

import parin;
import parin_kit.core.tool;
import leveldoc;
static import std.file;
static import std.process;
static import std.string;
static import std.path;
static import std.conv;

/// The Godot program as a path that can run: a name is looked up on the PATH. Empty when there is none.
string godotPath() {
    auto name = godotProgram;
    if (name.length == 0) return "";
    if (std.string.indexOf(name, '/') >= 0) {
        auto path = std.path.absolutePath(name);
        return isProgram(path) ? path : "";
    }
    auto paths = std.process.environment.get("PATH", "/usr/local/bin:/usr/bin:/bin");
    foreach (folder; std.string.split(paths, ":")) {
        if (folder.length == 0) continue;
        auto path = folder ~ "/" ~ name;
        if (std.file.exists(path) && isProgram(path)) return path;
    }
    return "";
}

private void noGodot(IStr what) {
    openMessage(what, "Can't find the Godot program \"{}\". Set it in Level > Godot program... (a name on the PATH or a full path).".fmt(godotProgram));
}

private bool hasGame(IStr what) {
    if (gameFolder.length) return true;
    openMessage(what, "The game folder isn't known. Start the editor from the game's editor/ folder, or with --game PATH.");
    return false;
}

// ---------------------------------------------------------------------------------------------------------------------
// Play level.

/// Saves the level, then starts the game on it.
void playLevel() {
    if (!hasGame("Play level")) return;
    saveDocument(&startPlay);
}

private void startPlay() {
    auto program = godotPath();
    if (program.length == 0) {
        noGodot("Play level");
        return;
    }
    if (isTestRun) {
        // Test runs don't start the game; they say what they would run.
        println("Play: ", program, " --path ", gameFolder, " -- --level ", ed.path);
        toast("Play {}".fmt(baseName(ed.path)));
        return;
    }
    if (startProgram(program, gameFolder, ["--path", gameFolder, "--", "--level", ed.path])) toast("Playing {}".fmt(baseName(ed.path)));
    else openMessage("Play level", "Could not start {}.".fmt(program));
}

// ---------------------------------------------------------------------------------------------------------------------
// Bake nav.

private ProgramRun bake;
private bool baking;
private float seconds = 0;
private long navTimeBefore;
private string logPath;

/// A bake that doesn't finish within this time is stopped (the game may not know `--bake-nav` and just run).
enum bakeTimeout = 300.0f;

bool isBaking() {
    return baking;
}

float bakeSeconds() {
    return seconds;
}

private string lastNavLine;
private float sinceRead = 0;

/// The last "[nav]" line the bake printed, empty before the first.
string bakeProgress() {
    return lastNavLine;
}

// Reads the last "[nav]" line of the bake's output.
private void readProgress() {
    try {
        if (!std.file.exists(logPath)) return;
        auto text = cast(string) std.file.read(logPath);
        foreach_reverse (l; std.string.splitLines(text)) {
            auto line = std.string.strip(l);
            if (line.length >= 5 && line[0 .. 5] == "[nav]") {
                lastNavLine = line.idup;
                return;
            }
        }
    } catch (Exception) {}
}

/// Saves the level, then runs the nav baker of the game on it.
void bakeNav() {
    if (baking || !hasGame("Bake nav")) return;
    saveDocument(&startBake);
}

private void startBake() {
    auto program = godotPath();
    if (program.length == 0) {
        noGodot("Bake nav");
        return;
    }
    logPath = std.path.buildPath(std.file.tempDir(), "paper_editor_bake_{}.log".fmt(std.process.thisProcessID));
    navTimeBefore = navFileTime();
    seconds = 0;
    sinceRead = 0;
    lastNavLine = null;
    if (!bake.start(program, gameFolder, ["--headless", "--path", gameFolder, "--fixed-fps", "120", "--", "--bake-nav", ed.path], logPath)) {
        openMessage("Bake nav", "Could not start {}.".fmt(program));
        return;
    }
    baking = true;
    toast("Baking nav...");
}

/// Stops a running bake.
void stopBake() {
    if (!baking) return;
    bake.stop();
    baking = false;
    toast("Stopped the bake");
}

/// Checks the bake. Call every frame.
void updateBake(float dt) {
    if (!baking) return;
    seconds += dt;
    sinceRead += dt;
    if (sinceRead >= 0.5f) {
        sinceRead = 0;
        readProgress();
    }
    if (bake.update()) {
        if (seconds > bakeTimeout) {
            bake.stop();
            baking = false;
            openMessage("Bake nav failed", "Godot didn't finish within " ~ std.conv.to!string(cast(int) bakeTimeout) ~ " seconds and was stopped. Does the game know --bake-nav yet?\n\n" ~ logTail());
        }
        return;
    }
    baking = false;
    readProgress();
    auto code = bake.exitCode;
    auto isNew = navFileTime() != navTimeBefore && navFileTime() != 0;
    if (code == 0 && isNew) {
        loadNav();
        toast(lastNavLine.length ? lastNavLine : "Nav baked: {} nodes, {} links".fmt(ed.nav.nodes.length, ed.nav.links.length));
        try std.file.remove(logPath); catch (Exception) {}
    } else if (code == 0) {
        openMessage("Bake nav", "Godot finished, but wrote no new " ~ std.path.baseName(navPath()) ~ ". Does the game know --bake-nav yet?\n\n" ~ logTail());
    } else if (code == 127) {
        openMessage("Bake nav failed", "Could not start {}.".fmt(godotProgram));
    } else {
        openMessage("Bake nav failed", "Godot stopped with exit code " ~ std.conv.to!string(code) ~ ".\n\n" ~ logTail());
    }
}

/// The last lines of the bake's output.
private string logTail() {
    try {
        auto text = std.file.readText(logPath);
        auto lines = std.string.splitLines(text);
        string[] kept;
        foreach (l; lines) if (std.string.strip(l).length) kept ~= l;
        if (kept.length > 8) kept = kept[$ - 8 .. $];
        if (kept.length == 0) return "It printed nothing.";
        string result;
        foreach (l; kept) result ~= (l.length > 160 ? l[0 .. 160] ~ "..." : l) ~ "\n";
        return result;
    } catch (Exception) {
        return "It printed nothing.";
    }
}

void freeBake() {
    if (baking) bake.stop();
    baking = false;
}

// ---------------------------------------------------------------------------------------------------------------------
// The Godot program setting.

void askGodotProgram() {
    static void done(int task, IStr text) {
        godotProgram = text.idup;
        toast(godotPath().length ? "Godot: {}".fmt(godotPath()) : "Can't find {} yet".fmt(text));
    }
    openTextDialog(TextRequest(0, "Godot program", "The Godot 4 program that plays levels and bakes their nav: a name on the PATH or a full path.",
        godotProgram, "OK", "Like godot or /opt/godot/godot", &done));
}
