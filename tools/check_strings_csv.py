"""Keep assets/i18n/strings.csv parseable. The file uses English text as the
translation key, so a line with an unquoted comma does not fail anything: the
row just splits into extra columns and Godot quietly keys it by the fragment
before the comma, or shifts every later language one column over. Two rows
shipped that way from the first localization commit until 2026-10-04 (the
intro comic's "For years, the machines served us." never translated, and the
"At 03:14" line put French text under German).

Fails (exit 1) on any row whose column count differs from the header, any key
that differs from its `en` cell, and any duplicate key.

Also fails on any translation that drops a key token its English text names
(`[V]`, `[E]`, `(Ctrl)` ...: HUD.KEY_TOKENS in scripts/ui/hud.gd; a token
listed under the same action, German `(Strg)` for `(Ctrl)`, counts as kept). The HUD swaps the
live binding in for the token after tr() (HUD.fill_keys, #504), so a cell
that spells the key another way shows the default key after a rebind.

Also fails on any task, wave or firewall `"label"` authored in
scripts/levels/level_defs.gd, or any default label the builder and task objects
fall back to, that has no row: the HUD passes them through tr(), which returns
the English key unchanged when the row is missing, so es/fr/de/pt players see
English mid-mission and nothing else notices (64 of 78 labels, 2026-10-04).

Also fails on any one-time coaching hint (GameState.teach_once: a literal, a
same-file constant, or a MECHANIC_HINTS/ELITE_HINTS value) with no row: the
HUD toast translates them, and until #317 none of the 30-odd hints had one.

Also fails on any story string with no row (#236): each StoryArc beat's
tagline, trace and lead, the act names, the overlord's act lines, the HUD's
taunt pools and the format strings the briefing, HUD and credits build.
The game-over screen's taunts, tips and formats likewise (#337).
Also fails on any boss epithet (`boss_epithet` in scripts/enemies/enemy_*.gd)
or BossPresence card/banner line with no row: the intro card and the phase
banner show them through tr().

Also fails on any skirmish toast (GameState.skirmish_event.emit anywhere under
scripts/: a literal title, either side of a `"A" if c else "B"` title, and a
literal or tr() description) with no row. The HUD shows `tr(title) - tr(desc)`;
until #331 a dozen toasts had no row, and three formatted their number into the
English text before tr() saw it, so no row could ever have matched.

Also fails on what the player reads during a mission (#135): any tr("...")
literal with no row; any pickup message or HUD toast that hands its English
straight to the screen (notify_pickup / _show_toast with a literal that spells a
word, outside tr()); the convoy's orders, the laser cues and the combat
directives with no row. Forty of these shipped in English in every language
until 2026-12-22. The menus' labels, tables and loading tips too, and every
entry of the two codexes (#590).

    python tools/check_strings_csv.py
"""
import csv
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV = os.path.join(ROOT, "assets", "i18n", "strings.csv")

# (file, regex) pairs whose first group is a string the HUD shows through tr().
LABEL_SOURCES = [
    # boss intro card: each boss's epithet, the card header and phase banners
    # (a path may be a glob)
    ("scripts/enemies/enemy_*.gd", r'boss_epithet(?:: String)? = "([^"]+)"'),
    ("scripts/ui/boss_presence.gd", r'(?:HEADER|FINAL_TITLE) := "([^"]+)"'),
    ("scripts/ui/boss_presence.gd", r'"(PHASE [IVX]+)"'),
    # every "label": "..." in the level defs (tasks, survive waves, firewalls)
    ("scripts/levels/level_defs.gd", r'"label":\s*"((?:[^"\\]|\\.)+)"'),
    # builder fallbacks: t.get("label", "Hack the terminal")
    ("scripts/levels/level_builder.gd", r'get\("label",\s*"((?:[^"\\]|\\.)+)"\)'),
    # task objects' own default labels and fallback banners
    ("scripts/systems/escape_zone.gd", r'var base_label: String = "([^"]+)"'),
    ("scripts/systems/haul_payload.gd", r'var base_label: String = "([^"]+)"'),
    ("scripts/systems/intercept_courier.gd", r'var base_label: String = "([^"]+)"'),
    ("scripts/systems/intercept_courier.gd", r'skirmish_event\.emit\("([^"]+)"'),
    ("scripts/systems/firewall_barrier.gd", r'skirmish_event\.emit\("([^"]+)"'),
    ("scripts/systems/firewall_barrier.gd", r'else "([^"]+)"\)'),
    # a survive wave's flood alerts (HUD skirmish toast) and their defaults
    ("scripts/levels/level_defs.gd", r'"(?:warn|drain)_(?:title|text)":\s*"((?:[^"\\]|\\.)+)"'),
    ("scripts/systems/flood_surge.gd", r'var (?:warn|drain)_(?:title|text): String = "([^"]+)"'),
    # a survive wave's weather alerts (level defs share the warn_* pattern above)
    ("scripts/levels/level_defs.gd", r'"clear_(?:title|text)":\s*"((?:[^"\\]|\\.)+)"'),
    ("scripts/systems/weather_shift.gd", r'var (?:warn|clear)_(?:title|text): String = "([^"]+)"'),
    # kill switches: default label, the watchdog's toasts (title and text), the
    # revert lines it cycles through, and the switch's own Label3D tags
    ("scripts/systems/kill_switch_bank.gd", r'var base_label: String = "([^"]+)"'),
    ("scripts/systems/kill_switch_bank.gd", r'skirmish_event\.emit\("([^"]+)"'),
    ("scripts/systems/kill_switch_bank.gd", r'skirmish_event\.emit\("[^"]+", "([^"]+)"'),
    ("scripts/systems/kill_switch_bank.gd", r'REVERT_TITLE := "([^"]+)"'),
    ("scripts/systems/kill_switch_bank.gd", r'(?m)^\t"([^"]+)",\r?$'),
    ("scripts/systems/kill_switch.gd", r'"(KILL SWITCH|OFF)"'),
    # hallucinated keycards: the toast title, its cycled lines and the decoy tag
    ("scripts/systems/keycard.gd", r'HALLUCINATION_TITLE := "([^"]+)"'),
    ("scripts/systems/keycard.gd", r'(?m)^\t"([^"]+)",\r?$'),
    ("scripts/systems/keycard.gd", r'_tag\.text = "([^"]+)"'),
    # the ALIGNED escort: default label, its state words, toasts and unit tag
    ("scripts/systems/aligned_escort.gd", r'var base_label: String = "([^"]+)"'),
    ("scripts/systems/aligned_escort.gd", r'"(?:down|moving|waiting)": "([^"]+)"'),
    ("scripts/systems/aligned_escort.gd", r'skirmish_event\.emit\("([^"]+)"'),
    ("scripts/systems/aligned_escort.gd", r'skirmish_event\.emit\("[^"]+", "([^"]+)"'),
    ("scripts/systems/aligned_escort.gd", r'_tag\.text = "([^"]+)"'),
    # the optional bonus objective: HUD tag and its toasts (labels are "label" in the defs)
    ("scripts/ui/hud.gd", r'tr\("(BONUS)"\)'),
    ("scripts/autoload/game_state.gd", r'skirmish_event\.emit\("(BONUS [A-Z]+)"'),
    # the story (#236): every beat's briefing tagline, trace log and SECTOR
    # CLEARED lead, the act names, the overlord's act lines and the HUD's
    # ambient taunts, plus the formats the briefing, HUD and credits build
    ("scripts/systems/story_arc.gd", r'"(?:tagline|trace|lead)":\s*"((?:[^"\\]|\\.)+)"'),
    ("scripts/systems/story_arc.gd", r'translate\("([^"]+)"\)'),
    ("scripts/ui/hud.gd", r'tr\("(◆ LEAD: %s)"\)'),
    ("scripts/cutscene/level_comic_briefing.gd", r'tr\("(◆ THE 03:14 TRACE · LOG %d/%d)"\)'),
    ("scripts/ui/credits.gd", r'"text": "(THE 03:14 TRACE)"'),
    # the game-over screen (#337): per-killer tips (the DEATH_TIPS values) and
    # the formats its taunt, recap and tip are built with
    ("scripts/ui/hud.gd", r'(?m)^\t"[A-Z0-9-]+": "([^"]+)",\r?$'),
    ("scripts/ui/hud.gd", r'tr\("(“%s”|Taken down by %s|%s  ·  %d kills  ·  objectives %d/%d|TIP: %s)"\)'),
    ("scripts/ui/hud.gd", r'"((?:RESPAWN|TRY AGAIN) \(SPACE\))"'),
]


# (file, const) pairs: every string literal in that constant array is shown
# through tr() (the story's act names and overlord pools, the HUD's taunts).
CONST_ARRAYS = [
    ("scripts/systems/story_arc.gd", "ACTS"),
    ("scripts/systems/story_arc.gd", "OVERLORD_LINES"),
    ("scripts/ui/hud.gd", "OVERLORD_TAUNTS"),
    ("scripts/ui/hud.gd", "OVERLORD_BOSS"),
    ("scripts/ui/hud.gd", "OVERLORD_LOWHP"),
    ("scripts/ui/hud.gd", "OVERLORD_RATTLED"),
    ("scripts/ui/hud.gd", "DEATH_TAUNTS"),
    ("scripts/ui/hud.gd", "DEATH_TIPS_GENERIC"),
]


def required_labels() -> dict:
    """Map each label the HUD translates to the first file that authors it."""
    out = {}
    for rel_glob, pattern in LABEL_SOURCES:
        paths = sorted(glob.glob(os.path.join(ROOT, rel_glob)))
        if not paths:
            out.setdefault("<no file matches %s>" % rel_glob, rel_glob)
        for path in paths:
            rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
            with open(path, encoding="utf-8") as f:
                src = f.read()
            for m in re.finditer(pattern, src):
                out.setdefault(m.group(1).replace('\\"', '"'), rel)
    for rel, name in CONST_ARRAYS:
        with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
            src = f.read()
        block = re.search(r"const %s\b[^=]*= \[(.*?)\n\]" % name, src, re.S)
        if block is None:
            out.setdefault("<const %s not found>" % name, rel)
            continue
        for s in re.findall(r'"((?:[^"\\]|\\.)+)"', block.group(1)):
            out.setdefault(s.replace('\\"', '"'), rel)
    return out


# One-time coaching hints (GameState.teach_once -> HUD toast, through tr()).
# A hint argument is a string literal (possibly on the next line), a constant
# in the same file, or a lookup into one of these hint dictionaries.
HINT_DICTS = ("MECHANIC_HINTS", "ELITE_HINTS", "MATCHUP_HINTS")


def _dict_values(src: str, name: str) -> list:
    m = re.search(r"const %s := \{(.*?)\n\}" % name, src, re.S)
    return re.findall(r'"[a-z_]+":\s*"((?:[^"\\]|\\.)+)"', m.group(1)) if m else []


def teach_hints() -> dict:
    """Map each teach-hint text to the file that authors it."""
    out = {}
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, "scripts")):
        for fn in files:
            if not fn.endswith(".gd"):
                continue
            path = os.path.join(dirpath, fn)
            rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
            with open(path, encoding="utf-8") as f:
                src = f.read()
            for m in re.finditer(r'teach_once\(\s*[^,()]+,\s*(?:tr\()?("((?:[^"\\]|\\.)+)"|[A-Z_][A-Z0-9_]*)', src):
                if m.group(2) is not None:
                    out.setdefault(m.group(2), rel)
                    continue
                const = re.search(r'const %s := "((?:[^"\\]|\\.)+)"' % m.group(1), src)
                if const:
                    out.setdefault(const.group(1), rel)
            for name in HINT_DICTS:
                if ("teach_once(" in src or "teach_elite" in src) and ("const %s" % name) in src:
                    for v in _dict_values(src, name):
                        out.setdefault(v, rel)
    return out


# GameState.skirmish_event.emit("TITLE" [if c else "TITLE2"], [tr(]"desc"...),
# where \s spans the line break of a call split over two lines.
_EMIT = re.compile(
    r'skirmish_event\.emit\(\s*"((?:[^"\\]|\\.)+)"'
    r'(?:\s+if\s+[^,"]+?\s+else\s+"((?:[^"\\]|\\.)+)")?'
    r'(?:\s*,\s*(?:tr\()?"((?:[^"\\]|\\.)+)")?')
# a helper that forwards its literals to the toast (HaulPayload._drop)
_FORWARDS = re.compile(r'\b_drop\([^,()]+(?:\([^()]*\))?[^,()]*,\s*"([^"]+)",\s*"([^"]+)"\)')


def skirmish_toasts() -> dict:
    """Map each literal skirmish toast title/description to the file that emits it."""
    out = {}
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, "scripts")):
        for fn in files:
            if not fn.endswith(".gd"):
                continue
            path = os.path.join(dirpath, fn)
            rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
            with open(path, encoding="utf-8") as f:
                src = f.read()
            for pattern in (_EMIT, _FORWARDS):
                for m in pattern.finditer(src):
                    for s in m.groups():
                        if s:
                            out.setdefault(s.replace('\\"', '"'), rel)
    return out


_LIT = r'"((?:[^"\\]|\\.)+)"'
# A literal handed to the toast line as it is: English in every language.
_RAW = re.compile(r'\b(?:notify_pickup|_show_toast|pickup_message\.emit|objective_blocked\.emit)\(\s*\(*' + _LIT)
_WORD = re.compile(r'[A-Za-z]{3}')
_CHEATS = ("☢ GOD MODE", "★ IMBA")  # developer cheats stay English
# (file, regex): in-mission text the HUD or a Label3D translates by itself, or a
# helper passes through tr().
MISSION_SOURCES = [
    ("scripts/levels/convoy_ride.gd", r'\b_toast\(\s*' + _LIT),
    ("scripts/systems/laser_sweep.gd", r'cue\.text = "([A-Z]+)"'),
    ("scripts/systems/laser_sweep.gd", r'cue\.text = [^\n]* else "([A-Z]+)"'),
    ("scripts/systems/laser_gate.gd", r'cue\.text = [^\n]* else "([A-Z]+)"'),
    ("scripts/autoload/game_state.gd", r'\{"id": "[a-z_]+", "name": "([A-Z ]+)",\s*\n\s*"desc": "[^"]+", "(?:damage|incoming|pickup|move|bounty_interval)"'),
    ("scripts/autoload/game_state.gd", r'\{"id": "[a-z_]+", "name": "[A-Z ]+",\s*\n\s*"desc": "([^"]+)", "(?:damage|incoming|pickup|move|bounty_interval)"'),
]


# The menus: a lone literal on a .text line translates by itself and needs a
# row; anything built (a format, a ternary, a concatenation) goes through tr().
MENU_FILES = [
    "scripts/ui/armory.gd", "scripts/ui/campaign_map.gd", "scripts/ui/credits.gd",
    "scripts/ui/encyclopedia.gd", "scripts/ui/hud.gd", "scripts/ui/key_tutorial.gd",
    "scripts/ui/loading_screen.gd", "scripts/ui/main_menu.gd", "scripts/ui/weapon_codex.gd",
    "scripts/cutscene/comic_intro.gd", "scripts/cutscene/cutscene_player.gd",
    "scripts/cutscene/level_comic_briefing.gd", "scripts/cutscene/victory_transmission.gd",
]
_TEXT_LINE = re.compile(r'(?m)(?:\.text|\b(?:lines|threat|pct|status|name_txt)(?:: String)?) (?:\+|:)?= (.*(?:\\\n.*)*)$')
_ANY_LIT = re.compile(r'"((?:[^"\\]|\\.)*)"')
_IN_TR = re.compile(r'\b(?:tr|translate)\(\s*' + _LIT + r'\s*\)')
# the game's name, the arcade callout that is English on purpose, a placeholder
# overwritten before it is seen, the editor's own button, a stat line
_MENU_ENGLISH = {"AI UPRISING", "◎ HEADSHOT!", "Score: 0", "◂ Return to Editor (F2)",
                 "%.0f dmg . %.1f/s . %d/%d . %s", "%d FPS"}
# (file, regex over the file): tables whose text a menu shows
MENU_TABLES = [
    ("scripts/ui/armory.gd", r'"desc": "([^"]+)"'),
    ("scripts/ui/armory.gd", r'_section_label\("([^"]+)"\)'),
    ("scripts/autoload/game_state.gd", r'"label": "([^"]+)", +"(?:per|cost|amount)"'),
    ("scripts/autoload/game_state.gd", r'"cost": \d+, "desc": "([^"]+)"'),
    ("scripts/ui/encyclopedia.gd", r'_section_title\("([^"]+)"'),
    ("scripts/ui/weapon_codex.gd", r'_(?:stat|bar)_row\("([^"]+)"'),
    ("scripts/ui/weapon_codex.gd", r'_title_label\("([^"]+)"\)'),
    ("scripts/levels/level_defs.gd", r'"objective": "([^"]+)"'),
    ("scripts/levels/level_defs.gd", r'"tag": "([^"]+)", "label"'),
    ("scripts/levels/level_defs.gd", r'\{"name": "(ACT [^"]+)"'),
    ("scripts/ui/key_tutorial.gd", r'"desc": "([^"]+)"'),
    # the codexes' entries: a robot's description and the names of the shared
    # chassis (its bullets are in codex_bullets), a gun's dossier and class line
    ("scripts/systems/enemy_codex.gd", r'"desc": "([^"]+)"'),
    ("scripts/systems/enemy_codex.gd", r'\{"name": "([^"]+)", "members"'),
    ("scripts/ui/weapon_codex.gd", r'(?m)^\t"[a-z]+": "([^"]+)",\r?$'),
    ("scripts/weapons/weapon_data.gd", r'"(ALT: [A-Z -]+)"'),
]


def codex_bullets() -> dict:
    """Every strength and weakness in the enemy codex."""
    rel = "scripts/systems/enemy_codex.gd"
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        src = f.read()
    lists = re.findall(r'"(?:strengths|weaknesses)": \[(.*)\],', src)
    return {s.replace('\\"', '"'): rel for block in lists for s in re.findall(_LIT, block)}


def menu_text() -> tuple:
    """The same pair as mission_text(), for the menus (#590)."""
    need, raw = {}, []
    for rel in MENU_FILES:
        with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
            src = f.read()
        for m in _TEXT_LINE.finditer(src):
            line = src.count("\n", 0, m.start()) + 1
            expr = re.sub(r'\s+#[^"]*$', "", m.group(1).split(" # ")[0]).strip()
            lone = re.fullmatch(_LIT + r'(?:;.*)?', expr)
            if lone:
                text = lone.group(1).replace("\\n", "\n")
                if _WORD.search(text) and text not in _MENU_ENGLISH:
                    need.setdefault(text, rel)
                continue
            rest = _IN_TR.sub("", expr)
            for lit in _ANY_LIT.finditer(rest):
                before = rest[:lit.start()]
                if before.endswith(("[", "get(", "action_key(")) or lit.group(1) in _MENU_ENGLISH:
                    continue  # a dictionary key
                if _WORD.search(re.sub(r"\[/?color[^\]]*\]", "", lit.group(1))):
                    raw.append("%s:%d %r" % (rel, line, lit.group(1)))
    tips = open(os.path.join(ROOT, "scripts/ui/loading_screen.gd"), encoding="utf-8").read()
    for tip in re.findall(_LIT, re.search(r"const TIPS := \[(.*?)\n\]", tips, re.S).group(1)):
        need.setdefault(tip, "scripts/ui/loading_screen.gd")
    for text, rel in codex_bullets().items():
        need.setdefault(text, rel)
    with open(os.path.join(ROOT, "scripts/ui/weapon_codex.gd"), encoding="utf-8") as f:
        for block in re.findall(r'const (?:FIRE|DMG)_NAMES := \[(.*)\]', f.read()):
            for text in re.findall(_LIT, block):
                need.setdefault(text, "scripts/ui/weapon_codex.gd")
    for rel, pattern in MENU_TABLES:
        with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
            for text in re.findall(pattern, f.read()):
                need.setdefault(text, rel)
    return need, raw


def mission_text() -> tuple:
    """(text that needs a row -> file, "file:line text" handed over untranslated)."""
    need, raw = {}, []
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, "scripts")):
        for fn in files:
            if not fn.endswith(".gd"):
                continue
            path = os.path.join(dirpath, fn)
            rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
            with open(path, encoding="utf-8") as f:
                src = re.sub(r"(?m)^[ \t]*#.*$", "", f.read())
            for m in re.finditer(r'\btr\(\s*' + _LIT + r'\s*\)', src):
                need.setdefault(m.group(1).replace("\\n", "\n").replace('\\"', '"'), rel)
            for m in _RAW.finditer(src):
                if _WORD.search(m.group(1)) and not m.group(1).startswith(_CHEATS):
                    raw.append("%s:%d %r" % (rel, src.count("\n", 0, m.start()) + 1, m.group(1)))
            for source, pattern in MISSION_SOURCES:
                if source == rel:
                    for m in re.finditer(pattern, src):
                        need.setdefault(m.group(1), rel)
    return need, raw


def key_tokens() -> dict:
    """The keys HUD.fill_keys replaces, read from HUD.KEY_TOKENS: token -> the
    tokens that stand for the same action. "[V]" or, where a hint spells the key
    in parentheses, "(Ctrl)"; a translation may name the key its own way
    ("(Strg)" in German), which HUD.KEY_TOKENS lists under the same action."""
    with open(os.path.join(ROOT, "scripts", "ui", "hud.gd"), encoding="utf-8") as f:
        m = re.search(r"const KEY_TOKENS := \{(.*?)\}", f.read(), re.S)
    if not m:
        return {}
    pairs = re.findall(r'"([\[(][^"\])]+[\])])"\s*:\s*"(\w+)"', m.group(1))
    by_action = {}
    for tok, action in pairs:
        by_action.setdefault(action, []).append(tok)
    return {tok: by_action[action] for tok, action in pairs}


def main() -> int:
    # The hints carry symbols (◆ ✦ ☠) a Windows cp1252 console cannot print.
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    with open(CSV, encoding="utf-8", newline="") as f:
        rows = list(csv.reader(f))
    header = rows[0]
    en = header.index("en")
    errors = []
    seen = {}
    tokens = key_tokens()
    if not tokens:
        errors.append("HUD.KEY_TOKENS not found in scripts/ui/hud.gd: the key-token check cannot run")
    for line, row in enumerate(rows[1:], start=2):
        if not row:
            continue
        if len(row) != len(header):
            errors.append("line %d: %d columns, header has %d (unquoted comma?): %r"
                          % (line, len(row), len(header), row[0]))
            continue
        if row[0] != row[en]:
            errors.append("line %d: key %r differs from its en cell %r" % (line, row[0], row[en]))
        for tok, same in tokens.items():
            if tok in row[en]:
                for col, cell in enumerate(row):
                    if col != 0 and cell and not any(t in cell for t in same):
                        errors.append("line %d: %s drops the key token %s of %r"
                                      % (line, header[col], tok, row[0][:50]))
        if row[0] in seen:
            errors.append("line %d: duplicate key %r (first on line %d)" % (line, row[0], seen[row[0]]))
        seen[row[0]] = line
    for label, rel in sorted(required_labels().items()):
        if label not in seen:
            errors.append("no row for label %r (%s)" % (label, rel))
    for hint, rel in sorted(teach_hints().items()):
        if hint not in seen:
            errors.append("no row for teach hint %r (%s)" % (hint, rel))
    for toast, rel in sorted(skirmish_toasts().items()):
        if toast not in seen:
            errors.append("no row for skirmish toast %r (%s)" % (toast, rel))
    need, raw = mission_text()
    menu_need, menu_raw = menu_text()
    for text, rel in menu_need.items():
        need.setdefault(text, rel)
    raw += menu_raw
    for text, rel in sorted(need.items()):
        if text not in seen:
            errors.append("no row for %r (%s)" % (text, rel))
    for where in raw:
        errors.append("shown in English in every language, wrap it in tr(): " + where)
    if errors:
        print("strings.csv: %d problem(s)" % len(errors))
        for e in errors:
            print("  " + e)
        return 1
    print("strings.csv OK: %d keys, %d languages" % (len(seen), len(header) - 1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
