"""Import CC0 sample packs as level-matched sound-id overrides.

AudioBus plays assets/audio/samples/<id>.ogg instead of the synth sound <id>, and
<id>_0.ogg .. <id>_7.ogg as no-repeat random variants. A raw drop-in changes the
mix: a Kenney impact is ~10 dB hotter or quieter than the synth it replaces, and
every caller's volume_db was tuned against the synth. This tool measures both and
bakes the gain into the file, so a sample lands at the synth's loudness.

Loudness = the loudest 50 ms RMS window (short one-shots are too brief for LUFS).
The synth is dense (little headroom between its RMS and its peak) and the packs
are dynamic, so a plain gain either clips or lands up to 5 dB short: the gain is
followed by a -1 dBFS limiter instead, and the encoded file is measured again
(the "out" column) so the match is checked, not assumed. Output is mono (every
world sound is positional) Ogg Vorbis q4, 44.1 kHz.

    godot --headless --path . --audio-driver Dummy res://tools/dump_synth.tscn -- --out=<synth dir>
    python tools/import_samples.py --packs <dir with the unzipped packs> --synth <synth dir>

Packs (CC0, https://kenney.nl): "Sci-Fi Sounds" 1.0 unzipped to <packs>/scifi,
"Impact Sounds" 1.0 unzipped to <packs>/impact. Credited in CREDITS.md.

Gunshots (#163) are layered, not swapped. A recorded shot is a crack 15 ms long:
35 to 73 % of its energy sits between 400 and 2,000 Hz, where the synth has 2 to
8 %, and its loudest 50 ms are 2 to 9 dB under the synth's. Matching that by gain
alone squashes it flat. So the recording gives the crack and the tail (above SPLIT,
its tail raised), the synth keeps its thump below, and the two together are driven
to the synth's loudness.

    python tools/import_samples.py --guns "<dir>/Prepared SFX Library" --synth <synth dir>

Source: "The Free Firearm Sound Library" (CC0), the prepared 194 MB archive at
https://opengameart.org/content/the-free-firearm-sound-library
Needs ffmpeg on PATH and numpy.
"""
import argparse
import glob
import os
import subprocess
import sys

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "audio", "samples")
RATE = 44100
MAX_VARIANTS = 8
LIMIT = 0.891  # -1 dBFS, linear, for ffmpeg's alimiter
GAIN_CAP_DB = 18.0
MATCH_DB = 1.5  # a take that cannot get this close to the synth is dropped, not squashed
MIN_VARIANTS = 3  # fewer surviving takes than this fails the run

# sound id -> (pack, file stem); every numbered take of the stem becomes a variant.
# Only ids with a pack sound that fits: these packs have no gunshots (see GUNS) and
# no music, so the music tracks stay synthesized.
MAPPING = {
    "impact_metal": ("impact", "impactMetal_medium"),
    "impact_concrete": ("impact", "impactGeneric_light"),
    "impact_stone": ("impact", "impactMining"),
    "impact_wood": ("impact", "impactWood_medium"),
    "footstep": ("impact", "footstep_concrete"),
    "explosion": ("scifi", "explosionCrunch"),
    "plasma_fire": ("scifi", "laserLarge"),
    "drone_shot": ("scifi", "laserSmall"),
}


# Extra ffmpeg filter for an id, before its level is matched. The plasma takes carry
# their weight below what a laptop plays: 4.9 dB under the M9 there (gun_report_probe).
SHAPE = {"plasma_fire": "treble=g=7:f=350:width_type=q:w=0.6"}

# sound id -> (folder, file, seconds kept, dB of the recording against the synth's thump).
# All "near distance" files; a file's shots, from each of its two microphones, are the takes.
GUNS = {
    "pistol_fire": ("Walther PPQ", "X_39P.wav", 0.40, 0.0),
    "rifle_fire": ("AR-15", "D_32P.wav", 0.32, 0.0),
    "shotgun_fire": ("Model 12", "K_22P.wav", 0.70, 3.0),
    "magnum_fire": ("1911", "A_42P.wav", 0.70, 2.0),
    "longshot_fire": ("Mosin Nagant", "M_21P.wav", 1.20, 6.0),
    "chaingun_fire": ("AK-47", "C_28P.wav", 0.22, 0.0),
}
GUN_TAKES = 4
SPLIT = 250.0  # Hz: the synth below, the recording above
AIR = 5000.0  # Hz: some of the synth's hiss stays over this, the recordings have 1 % there
AIR_MIX = 0.35
LEAD = 0.001  # s kept before a shot's onset
TAIL_LIFT = 0.35  # exponent: 0 leaves the recording's decay, 1 flattens it
TAIL_MAX_DB = 14.0


def decode(path, channel=None):
    mono = ["-ac", "1"] if channel is None else ["-af", "pan=mono|c0=c%d" % channel]
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path] + mono + ["-ar", str(RATE), "-f", "f32le", "-"],
        check=True, capture_output=True).stdout
    return np.frombuffer(raw, dtype=np.float32)


def loudest_window_db(x):
    win = int(RATE * 0.05)
    if len(x) < win:
        x = np.pad(x, (0, win - len(x)))
    sq = np.convolve(x.astype(np.float64) ** 2, np.ones(win) / win, mode="valid")
    return 10.0 * np.log10(max(sq.max(), 1e-12))


def filtered(x, cut, high):
    """Second-order Butterworth high- or low-pass, causal (no ringing before the shot)."""
    k = np.tan(np.pi * cut / RATE)
    n = 1.0 / (1.0 + np.sqrt(2.0) * k + k * k)
    b = n if high else k * k * n
    b1 = -2.0 * b if high else 2.0 * b
    a1, a2 = 2.0 * (k * k - 1.0) * n, (1.0 - np.sqrt(2.0) * k + k * k) * n
    out = np.zeros(len(x))
    x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x.tolist()):
        y = b * v + b1 * x1 + b * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, y
        out[i] = y
    return out


def onsets(x):
    """Where each shot in a recording starts."""
    env = np.sqrt(np.convolve(x.astype(np.float64) ** 2, np.ones(64) / 64, mode="same"))
    level, out, i = env.max() * 0.35, [], 0
    while i < len(x):
        over = np.nonzero(env[i:] > level)[0]
        if not len(over):
            break
        out.append(i + int(over[0]))
        i = out[-1] + RATE  # the files leave seconds between single shots
    return out


def padded(x, n):
    return np.pad(np.asarray(x[:n], dtype=np.float64), (0, max(0, n - len(x))))


def layered(shot, synth, n, mix_db):
    """A recorded shot over the synth's thump, both n samples long."""
    crack = filtered(padded(shot, n), SPLIT, True)
    env = np.sqrt(np.convolve(crack ** 2, np.ones(220) / 220, mode="same")) + 1e-6
    lift = np.minimum((env / env.max()) ** -TAIL_LIFT, 10 ** (TAIL_MAX_DB / 20))
    crack *= np.convolve(lift, np.ones(220) / 220, mode="same")
    body = padded(synth, n)
    thump = filtered(body, SPLIT, False)
    crack *= 10 ** ((loudest_window_db(thump) + mix_db - loudest_window_db(crack)) / 20)
    out = thump + crack + AIR_MIX * filtered(body, AIR, True)
    fade = int(n * 0.35)
    out[-fade:] *= np.cos(np.linspace(0, np.pi / 2, fade)) ** 2
    return out


def clear_takes(sid):
    """Remove an id's takes; a take's .import stays while its file will come back."""
    for old in glob.glob(os.path.join(OUT, sid + ".*")) + glob.glob(os.path.join(OUT, sid + "_[0-9].*")):
        if not old.endswith(".import") or not os.path.exists(old[:-len(".import")]):
            os.remove(old)


def encode(x, dst):
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "1", "-i", "-",
         "-c:a", "libvorbis", "-q:a", "6", dst],
        input=x.astype(np.float32).tobytes(), check=True)


def import_guns(root, synth_dir, only):
    failed = []
    print("%-16s %4s %8s %8s %8s %7s %8s" % ("id", "take", "synth", "drive", "out", "len s", "bytes"))
    for sid, (folder, name, secs, mix_db) in GUNS.items():
        if only and sid not in only:
            continue
        synth = decode(os.path.join(synth_dir, sid + ".wav"))
        ref = loudest_window_db(synth)
        mics = [decode(os.path.join(root, folder, name), c) for c in (0, 1)]
        shots = [m[max(0, o - int(LEAD * RATE)):] for m in mics for o in onsets(m)][:GUN_TAKES]
        clear_takes(sid)
        kept = 0
        for shot in shots:
            mixed = layered(shot, synth, int(secs * RATE), mix_db)
            dst = os.path.join(OUT, "%s_%d.ogg" % (sid, kept))
            drive = ref - loudest_window_db(mixed)
            for _ in range(8):  # tanh eats some of the drive, as in the synth itself
                encode(np.tanh(mixed * 10 ** (drive / 20)) * LIMIT, dst)
                out = loudest_window_db(decode(dst))
                if abs(out - ref) <= 0.2:
                    break
                drive += ref - out
            ok = abs(out - ref) <= MATCH_DB
            print("%-16s %4d %8.1f %+8.1f %8.1f %7.2f %8s" % (
                sid if kept == 0 else "", kept, ref, drive, out, secs, os.path.getsize(dst) if ok else "dropped"))
            if ok:
                kept += 1
            else:
                os.remove(dst)
        if kept < MIN_VARIANTS:
            failed.append(sid)
    if failed:
        sys.exit("fewer than %d takes within %.1f dB of the synth: %s" % (MIN_VARIANTS, MATCH_DB, ", ".join(failed)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--packs", help="unzipped Kenney packs")
    ap.add_argument("--guns", help="the unpacked firearm library")
    ap.add_argument("--synth", required=True)
    ap.add_argument("--only", default="", help="comma-separated ids")
    args = ap.parse_args()
    if not args.packs and not args.guns:
        ap.error("give --packs, --guns or both")
    only = set(filter(None, args.only.split(",")))
    os.makedirs(OUT, exist_ok=True)
    if args.guns:
        import_guns(args.guns, args.synth, only)
    if not args.packs:
        return
    print("%-16s %4s %8s %8s %8s %8s %7s %8s" % ("id", "take", "synth", "source", "gain", "out", "len s", "bytes"))
    failed = []
    for sid, (pack, stem) in MAPPING.items():
        if only and sid not in only:
            continue
        ref_path = os.path.join(args.synth, sid + ".wav")
        if not os.path.exists(ref_path):
            sys.exit("no synth dump for %s at %s" % (sid, ref_path))
        ref = loudest_window_db(decode(ref_path))
        srcs = sorted(glob.glob(os.path.join(args.packs, pack, "Audio", stem + "_[0-9][0-9][0-9].ogg")))[:MAX_VARIANTS]
        if not srcs:
            sys.exit("no %s takes in pack %s" % (stem, pack))
        clear_takes(sid)
        shape = SHAPE[sid] + "," if sid in SHAPE else ""
        kept = 0
        for i, src in enumerate(srcs):
            x = decode(src)
            level = loudest_window_db(x)
            gain = max(-GAIN_CAP_DB, min(GAIN_CAP_DB, ref - level))
            dst = os.path.join(OUT, "%s_%d.ogg" % (sid, kept))
            out = level
            for _ in range(3):  # the limiter eats some of the gain; top up and re-encode
                subprocess.run(
                    ["ffmpeg", "-v", "error", "-y", "-i", src, "-af",
                     shape + "volume=%.2fdB,alimiter=limit=%.3f:level=disabled:attack=1:release=40" % (gain, LIMIT),
                     "-ac", "1", "-ar", str(RATE), "-c:a", "libvorbis", "-q:a", "4", dst],
                    check=True)
                out = loudest_window_db(decode(dst))
                if abs(out - ref) <= 0.5 or gain >= GAIN_CAP_DB:
                    break
                gain = min(GAIN_CAP_DB, gain + (ref - out))
            ok = abs(out - ref) <= MATCH_DB
            print("%-16s %4d %8.1f %8.1f %+8.1f %8.1f %7.2f %8s" % (
                sid if i == 0 else "", i, ref, level, gain, out, len(x) / RATE,
                os.path.getsize(dst) if ok else "dropped"))
            if ok:
                kept += 1
            else:
                os.remove(dst)
        if kept < MIN_VARIANTS:
            failed.append(sid)
    if failed:
        sys.exit("fewer than %d takes within %.1f dB of the synth: %s" % (MIN_VARIANTS, MATCH_DB, ", ".join(failed)))


if __name__ == "__main__":
    main()
