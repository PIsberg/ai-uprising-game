# Verification and Testing Strategy

We follow a rigorous automated verification philosophy. Every feature added to the codebase should have a corresponding test scene called a "probe."

## Verification Philosophy
<!-- lat: { "require-code-mention": true } -->
All changes should be proved headlessly. Every logic test ships with a matching pair:
1. A logic probe script (`.gd`).
2. A matching probe scene (`.tscn`).
Probes run in Godot's headless mode and print either `RESULT PASS` or `RESULT FAIL`; the suite runners also fail a probe that logged a `SCRIPT ERROR`, since a runtime error skips the rest of its coroutine (#267).

## Test Probes Guidelines
To ensure test probes run correctly and do not freeze:
* **Spawn Floors:** Always instantiate a floor node (`StaticBody3D`, collision layer 1). Character Body movement asserts will fail if entities fall indefinitely.
* **Avoid Long Timers:** Use short loops (0.25s - 0.3s) to poll for condition checks. Long `SceneTreeTimer` delays stall autoload updates under headless execution.
* **Execution Watchers:** Scene tree modifications can delete the active scene. Run watch/cleanup functions from node watchers parented directly under root.

## Execution CLI
Command-line tools to execute single probes or the entire test suite.

* Run the full headless test runner suite:
  ```sh
  tools/run_tests.sh
  # On Windows:
  tools/run_tests.ps1
  ```
  A failed probe is reported with its script errors, its own lines starting with `FAIL `, then its last 20 lines.
* Run one part of it, as CI does (`suite` in `.github/workflows/ci.yml`, ten jobs side by side; `verify` is red unless every part, the checks and the scene loads passed):
  ```sh
  SHARD=3/10 tools/run_tests.sh
  ```
  `tools/probe_shard.py` deals the probes out by the seconds that stand behind the slow ones in `tools/probes.txt`; `--plan 10` shows how long each part takes, and `--self-test` (CI) proves that no probe is lost or run twice for 1 to 20 parts.
* Run a single logic test:
  ```sh
  godot --headless --path . --audio-driver Dummy res://tests/<test_name>_probe.tscn
  ```

## Integrity and Lattice Verification
Ensures suite manifests stay synchronized and architectural references remain intact.

* Verify probe manifest consistency against `tests/README.md`:
  ```sh
  python tools/check_suite_manifest.py
  ```
* Verify every localization row parses into one column per language (an unquoted comma in `assets/i18n/strings.csv` silently re-keys or shifts a row), and that every task, wave and firewall label in the level defs, every builder default label, every literal skirmish toast title and description emitted anywhere under `scripts/`, and every story string (StoryArc taglines, trace logs, leads, act names, overlord lines, the HUD's overlord pools and the formats built around them) and every game-over taunt, tip and format has a row:
  ```sh
  python tools/check_strings_csv.py
  ```
* Verify no texture extracted from a GLB is left beside a model that embeds its own images (the export ships every such file unused; 207 of them were 179 MB of the pack). Any image named `<model>_*` beside `<model>.glb` counts, unless a text resource names it or a glTF model loads it by URI:
  ```sh
  python tools/check_glb_leftovers.py
  ```
* Verify every tracked `.gd` and `.gdshader` has its Godot `.uid` sidecar tracked beside it, and no tracked `.uid` outlives its file. An uncommitted sidecar gets a fresh random `uid://` on every other checkout, so scenes saved on two machines disagree. A missing one comes from `godot --headless --path . --import`:
  ```sh
  python tools/check_script_uids.py
  ```
* Verify no tracked file is over its size budget: 50 MB for any file (GitHub's warning threshold) and 3 MB for a still under `docs/`. The capture tools save at window size (3840x2400, 5 to 13 MB a PNG); `python tools/shrink_screenshots.py` takes a README still down to 1600 px wide. Frame dumps and verification shots from the capture tools (`docs/screenshots/<tool>/`) are gitignored:
  ```sh
  python tools/check_large_files.py
  ```
* Verify every tracked still in `docs/screenshots/` is referenced from a tracked .md or .html file (the README gallery). The `tests/promo_*` capture scripts write to the gitignored `docs/screenshots/promo/` (`tests/promo_out.gd`); copy a still from there to refresh the gallery:
  ```sh
  python tools/check_screenshot_refs.py
  ```
* Verify the imported assets a release ships stay inside their size budget (the pack is almost all `.godot/imported`, so this tracks build size without exporting). Needs a populated `.godot`; the budgets in the script are a ratchet, lowered when an asset pass lands. It also fails on any shipped texture over 1 MB imported lossless: 2D art goes lossy, a texture on a mesh VRAM-compressed with mipmaps (a headless import never runs the editor's detect-3D step, so extracted model textures stay lossless until set). It also fails on a shipped model (`.glb`/`.gltf`/`.fbx`/`.obj`) whose `res://` path no game file names: the export packs every resource, so a model superseded by a fork or a v2 keeps shipping (14 such models, plus 3 textures only one of them used, were 17.7 MB of imports on 2026-10-17):
  ```sh
  python tools/check_import_budget.py
  ```
* Verify every section `CLAUDE.md` names in its list of traps exists, and every `[[file#Section]]` in `CLAUDE.md` and `README.md` (`lat check` reads neither):
  ```sh
  python tools/check_lat_names.py
  ```
* Validate Agent Lattice documentation links and code references:
  ```sh
  lat check
  # Or via npm script:
  npm run lat:check
  ```
