#!/usr/bin/env python3
"""
Synthesize a 44.0s studio-grade Kimi-style tech-luxury electronic soundtrack + synced UI SFX
for the SkillDock Demo Promotional Video (120 BPM, 48kHz stereo WAV).
"""
import math
import wave
import struct
import numpy as np
from scipy import signal

SR = 48000
DUR = 52.0
N = int(SR * DUR)
BPM = 120.0
BEAT = 60.0 / BPM  # 0.5s per beat, 2.0s per bar

t = np.arange(N, dtype=np.float64) / SR
L = np.zeros(N, dtype=np.float64)
R = np.zeros(N, dtype=np.float64)


def add_stereo(start_s, sig_l, sig_r=None, gain=1.0):
    if sig_r is None:
        sig_r = sig_l
    idx = int(round(start_s * SR))
    if idx >= N:
        return
    end = min(N, idx + len(sig_l))
    if end <= idx:
        return
    sl = slice(0, end - idx)
    L[idx:end] += sig_l[sl] * gain
    R[idx:end] += sig_r[sl] * gain


def midi_hz(m):
    return 440.0 * (2.0 ** ((m - 69.0) / 12.0))


def soft_clip(x, drive=1.0):
    return np.tanh(x * drive) / np.tanh(drive)


def adsr(n, a_s, d_s, s_lvl, r_s):
    env = np.ones(n, dtype=np.float64)
    na = max(1, int(a_s * SR))
    nd = max(1, int(d_s * SR))
    nr = max(1, int(r_s * SR))
    if na < n:
        env[:na] = np.linspace(0, 1, na)
    if na + nd < n:
        env[na:na + nd] = np.linspace(1, s_lvl, nd)
        env[na + nd:] = s_lvl
    if nr < n:
        env[-nr:] *= np.linspace(1, 0, nr)
    return env


def lowpass(x, cutoff, order=3):
    nyq = SR * 0.5
    b, a = signal.butter(order, min(0.95, cutoff / nyq), btype="low")
    return signal.lfilter(b, a, x)


def highpass(x, cutoff, order=2):
    nyq = SR * 0.5
    b, a = signal.butter(order, max(0.001, cutoff / nyq), btype="high")
    return signal.lfilter(b, a, x)


def bandpass(x, lo, hi, order=2):
    nyq = SR * 0.5
    b, a = signal.butter(order, [max(0.001, lo / nyq), min(0.95, hi / nyq)], btype="band")
    return signal.lfilter(b, a, x)


# ============================================================
# 1. CHORD PROGRESSION (Deep futuristic minor-9 / Dorian feel)
#    Key: D minor / F major9 (Am9 -> Fmaj9 -> Cmaj9 -> Gsus4)
#    Spacious, rational, Kimi/Moonshot cosmic tech-luxury vibe
# ============================================================
chords = [
    # (start, dur, midi_notes, cutoff_start, cutoff_end, gain)
    (0.0,  5.5, [45, 52, 57, 60, 64, 67], 360, 1200, 0.24),  # Act 1: Am9 mysterious swell
    (5.5,  4.5, [41, 48, 53, 57, 60, 64], 1600, 2600, 0.28), # Act 2: Fmaj9 ignition bloom
    (10.0, 6.0, [48, 55, 60, 64, 67, 71], 1400, 2200, 0.25), # Act 3: Cmaj9 swarm radiance
    (16.0, 6.5, [43, 50, 55, 60, 62, 67], 1300, 2400, 0.26), # Act 4: Gsus4 -> bright clarity
    (22.5, 5.5, [45, 52, 57, 60, 64, 67], 1200, 2100, 0.25), # Act 5: Am9 surgical precision
    (28.0, 5.5, [41, 48, 53, 57, 60, 64], 1500, 2600, 0.26), # Act 6: Fmaj9 matrix momentum
    (33.5, 8.0, [43, 50, 55, 59, 62, 67], 1600, 2800, 0.26), # Act 7: Gmaj9 14-rule radar & MCP sync
    (41.5, 5.5, [48, 55, 60, 64, 67, 71], 1800, 3000, 0.27), # Act 8: Cmaj9 triumphant rollback & CLI
    (47.0, 5.0, [45, 52, 57, 60, 64, 71], 2200, 480,  0.29), # Act 9: Am9/add11 warm cosmic outro
]

for start, dur, notes, c0, c1, gain in chords:
    n_s = int(dur * SR)
    tt = np.arange(n_s) / SR
    pad_l = np.zeros(n_s)
    pad_r = np.zeros(n_s)
    for i, m in enumerate(notes):
        f = midi_hz(m)
        det = 1.0035 if (i % 2 == 0) else 0.9965
        # Rich warm glass pad (saw + triangle blend)
        w1 = np.sin(2 * np.pi * f * tt) + 0.32 * np.sin(2 * np.pi * 2 * f * tt) + 0.12 * np.sin(2 * np.pi * 3 * f * tt)
        w2 = np.sin(2 * np.pi * f * det * tt + 0.4) + 0.28 * np.sin(2 * np.pi * 2 * f * det * tt)
        pan = 0.25 + 0.5 * (i / max(1, len(notes) - 1))
        pad_l += (w1 * (1 - pan * 0.4) + w2 * 0.4) / len(notes)
        pad_r += (w2 * (0.6 + pan * 0.4) + w1 * 0.4) / len(notes)
    env = adsr(n_s, min(0.9, dur * 0.22), 0.4, 0.78, min(1.8, dur * 0.32))
    # Subtle slow shimmer LFO
    lfo = 0.88 + 0.12 * np.sin(2 * np.pi * 0.5 * tt)
    pad_l = lowpass(pad_l * env * lfo, (c0 + c1) * 0.5)
    pad_r = lowpass(pad_r * env * lfo, (c0 + c1) * 0.5)
    add_stereo(start, pad_l, pad_r, gain)


# ============================================================
# 2. SUB-BASS PULSE (Tight, modern Apple/Kimi launch groove)
# ============================================================
def synth_bass_note(freq, dur_s, punch=1.0):
    n_s = int(dur_s * SR)
    tt = np.arange(n_s) / SR
    sub = np.sin(2 * np.pi * freq * tt)
    harm = 0.35 * np.sin(2 * np.pi * freq * 2 * tt) * np.exp(-tt * 7.0)
    click = 0.12 * np.sin(2 * np.pi * freq * 4 * tt) * np.exp(-tt * 40.0) * punch
    env = adsr(n_s, 0.008, 0.12, 0.55, min(0.12, dur_s * 0.3))
    return soft_clip((sub + harm + click) * env, 1.4)


bass_roots = [
    (5.5, 10.0, 33),   # A1
    (10.0, 16.0, 36),  # C2
    (16.0, 22.5, 31),  # G1
    (22.5, 28.0, 33),  # A1
    (28.0, 33.5, 29),  # F1
    (33.5, 41.5, 31),  # G1 (14-rule radar & MCP sync)
    (41.5, 47.0, 36),  # C2 (Preview/Rollback & CLI)
]
for seg_s, seg_e, root_midi in bass_roots:
    pos = seg_s
    step = 0
    while pos < seg_e - 0.15:
        # Syncopated modern electronic bass pattern (0.5, 0.5, 0.25, 0.75)
        step_durs = [0.5, 0.5, 0.25, 0.75]
        d = min(step_durs[step % 4], seg_e - pos)
        m = root_midi + (12 if (step % 8 == 6) else 0)
        sig = synth_bass_note(midi_hz(m), d * 0.92)
        add_stereo(pos, sig, sig, 0.32)
        pos += d
        step += 1

# Deep Act 1 cinematic sub-drone & Act 8 final sub boom
drone_n = int(5.5 * SR)
drone_t = np.arange(drone_n) / SR
drone = np.sin(2 * np.pi * midi_hz(33) * drone_t) * np.linspace(0.25, 0.95, drone_n)
drone *= adsr(drone_n, 0.8, 0.2, 0.85, 0.4)
add_stereo(0.0, drone, drone, 0.24)

outro_sub_n = int(4.8 * SR)
outro_t = np.arange(outro_sub_n) / SR
outro_sub = np.sin(2 * np.pi * midi_hz(33) * outro_t) * np.exp(-outro_t * 0.65)
add_stereo(47.0, outro_sub, outro_sub, 0.34)


# ============================================================
# 3. CRYSTALLINE GLASS ARPEGGIO (Precision digital clockwork)
# ============================================================
def synth_pluck(freq, dur_s=0.38):
    n_s = int(dur_s * SR)
    tt = np.arange(n_s) / SR
    # Bell-like FM crystalline pluck (Kimi rational tech tone)
    mod = np.sin(2 * np.pi * freq * 2.0 * tt) * np.exp(-tt * 18.0) * 1.6
    car = np.sin(2 * np.pi * freq * tt + mod)
    car += 0.22 * np.sin(2 * np.pi * freq * 3.0 * tt) * np.exp(-tt * 24.0)
    env = (1.0 - np.exp(-tt * 420.0)) * np.exp(-tt * 9.5)
    return car * env


arp_sections = [
    (6.0,  10.0, [64, 67, 72, 76, 72, 67, 71, 74], 0.12),
    (10.0, 16.0, [60, 64, 67, 71, 76, 71, 67, 64], 0.14),
    (16.0, 22.5, [62, 67, 71, 74, 79, 74, 71, 67], 0.13),
    (22.5, 28.0, [64, 67, 69, 72, 76, 72, 69, 67], 0.14),
    (28.0, 33.5, [60, 64, 65, 69, 72, 76, 72, 69], 0.15),
    (33.5, 41.5, [62, 67, 71, 74, 76, 74, 71, 67], 0.14),
    (41.5, 47.0, [64, 67, 71, 72, 76, 79, 76, 72], 0.15),
]
for seg_s, seg_e, pat, g in arp_sections:
    pos = seg_s
    idx = 0
    while pos < seg_e - 0.05:
        note = pat[idx % len(pat)]
        pl = synth_pluck(midi_hz(note), 0.36)
        pan = 0.28 if (idx % 2 == 0) else 0.72
        add_stereo(pos, pl * (1 - pan * 0.55), pl * (0.45 + pan * 0.55), g)
        # Subtle stereo ping-pong delay echo (+0.375s)
        if pos + 0.375 < seg_e + 0.4:
            add_stereo(pos + 0.375, pl * (0.45 + pan * 0.55), pl * (1 - pan * 0.55), g * 0.32)
        pos += 0.25  # crisp 8th notes at 120 BPM
        idx += 1


# ============================================================
# 4. MINIMALIST TECH PERCUSSION (Tight kick + micro-hats + rim)
# ============================================================
rng = np.random.default_rng(202612)


def synth_kick():
    n_s = int(0.24 * SR)
    tt = np.arange(n_s) / SR
    f = 46.0 + 135.0 * np.exp(-tt * 38.0)
    phase = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(phase) * np.exp(-tt * 14.0)
    click = np.sin(2 * np.pi * 1900 * tt) * np.exp(-tt * 180.0) * 0.18
    return soft_clip((body + click) * 1.15, 1.3)


def synth_hat(open_h=False):
    dur_s = 0.11 if open_h else 0.035
    n_s = int(dur_s * SR)
    tt = np.arange(n_s) / SR
    noise = rng.standard_normal(n_s)
    filt = highpass(noise, 7800, order=3)
    env = np.exp(-tt * (28.0 if open_h else 110.0))
    return filt * env


def synth_rim():
    n_s = int(0.055 * SR)
    tt = np.arange(n_s) / SR
    tone = np.sin(2 * np.pi * 920 * tt) * np.exp(-tt * 95.0)
    snap = bandpass(rng.standard_normal(n_s), 2200, 6200) * np.exp(-tt * 120.0) * 0.45
    return tone + snap


kick_wav = synth_kick()
hat_c = synth_hat(False)
hat_o = synth_hat(True)
rim_wav = synth_rim()

# Driving pulse from Act 2 ignition (6.0s) through Act 8 climax (46.5s)
beat_t = 6.0
b_idx = 0
while beat_t < 46.6:
    # Tight 4-on-the-floor kick with gentle dynamics
    k_gain = 0.36 if beat_t < 10.0 else 0.44
    add_stereo(beat_t, kick_wav, kick_wav, k_gain)
    # Subtle offbeat micro hi-hat
    if beat_t + 0.25 < 46.8:
        add_stereo(beat_t + 0.25, hat_o * 0.9, hat_o * 1.05, 0.075)
    # 16th-note precision tick hats during energetic sections
    if 10.0 <= beat_t < 46.5:
        for sub_i in (1, 3):
            if beat_t + sub_i * 0.125 < 46.8:
                add_stereo(beat_t + sub_i * 0.125, hat_c * 1.05, hat_c * 0.9, 0.05)
    # Crisp tech rimshot on beats 2 & 4
    if b_idx % 2 == 1 and beat_t >= 10.0:
        add_stereo(beat_t, rim_wav * 0.85, rim_wav * 1.0, 0.16)
    beat_t += BEAT
    b_idx += 1


# ============================================================
# 5. PRECISION SYNCED CINEMATIC TRANSITIONS & UI FOLEY SFX
# ============================================================
def synth_whoosh(dur_s=0.65, rise=True):
    n_s = int(dur_s * SR)
    tt = np.arange(n_s) / SR
    noise = rng.standard_normal(n_s)
    # Time-varying resonance approximated by blending low & mid-high bands
    lo = lowpass(noise, 650)
    hi = bandpass(noise, 900, 4800)
    p = tt / dur_s
    env = np.sin(np.pi * p) ** 1.4
    blend = p if rise else (1.0 - p)
    sig = (lo * (1.0 - blend * 0.5) + hi * blend * 0.9) * env
    return sig


def synth_impact():
    n_s = int(1.1 * SR)
    tt = np.arange(n_s) / SR
    f = 38.0 + 110.0 * np.exp(-tt * 14.0)
    sub = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-tt * 3.4)
    shimmer = np.sin(2 * np.pi * midi_hz(76) * tt) * np.exp(-tt * 4.5) * 0.14
    burst = lowpass(rng.standard_normal(n_s), 1600) * np.exp(-tt * 18.0) * 0.25
    return soft_clip(sub + shimmer + burst, 1.35)


def synth_ui_click(freq=1450.0):
    n_s = int(0.032 * SR)
    tt = np.arange(n_s) / SR
    sig = np.sin(2 * np.pi * freq * tt) * np.exp(-tt * 160.0)
    sig += 0.4 * np.sin(2 * np.pi * freq * 1.5 * tt) * np.exp(-tt * 200.0)
    return sig


def synth_confirm_chime():
    n_s = int(0.55 * SR)
    tt = np.arange(n_s) / SR
    c1 = np.sin(2 * np.pi * midi_hz(72) * tt) * np.exp(-tt * 9.0)
    c2 = np.zeros(n_s)
    off = int(0.08 * SR)
    c2[off:] = np.sin(2 * np.pi * midi_hz(79) * tt[:-off]) * np.exp(-tt[:-off] * 7.0)
    return (c1 + c2) * 0.6


# Scene transitions & signature moments
add_stereo(4.95, synth_whoosh(0.6, True), synth_whoosh(0.6, True), 0.22)     # Rise into brand ignition
add_stereo(5.50, synth_impact(), synth_impact(), 0.48)                       # Act 2 SKILLDOCK ignition hit!
add_stereo(9.55, synth_whoosh(0.5, True), synth_whoosh(0.5, True), 0.18)     # Rise into Agent Swarm
add_stereo(10.00, synth_impact(), synth_impact(), 0.34)                      # Act 3 Swarm radial bloom!

# Rapid crystalline ticks as Swarm Agent cards snap online (10.5s - 13.8s)
for i in range(12):
    ts = 10.55 + i * 0.24
    ch = synth_ui_click(1100 + i * 75)
    pan = 0.2 + 0.6 * ((i % 4) / 3.0)
    add_stereo(ts, ch * (1 - pan * 0.4), ch * (0.6 + pan * 0.4), 0.12)

add_stereo(15.55, synth_whoosh(0.5, True), synth_whoosh(0.5, True), 0.18)    # Zoom into Desktop UI
add_stereo(16.00, synth_impact(), synth_impact(), 0.28)                      # Act 4 Desktop reveal
# UI tab clicks in Act 4
add_stereo(18.6, synth_ui_click(1600), synth_ui_click(1600), 0.18)
add_stereo(20.4, synth_ui_click(1850), synth_ui_click(1850), 0.18)

add_stereo(22.1, synth_whoosh(0.45, True), synth_whoosh(0.45, True), 0.17)   # Act 5 Source & Diff
add_stereo(24.0, synth_ui_click(1500), synth_ui_click(1500), 0.15)
add_stereo(25.2, synth_ui_click(1750), synth_ui_click(1750), 0.14)

add_stereo(27.6, synth_whoosh(0.45, True), synth_whoosh(0.45, True), 0.18)   # Act 6 Matrix sweep
add_stereo(28.0, synth_impact(), synth_impact(), 0.26)
for i in range(6):
    add_stereo(28.9 + i * 0.28, synth_ui_click(1300 + i * 110), synth_ui_click(1300 + i * 110), 0.10)

add_stereo(33.1, synth_whoosh(0.45, True), synth_whoosh(0.45, True), 0.18)   # Act 7 14-rule & MCP sync
add_stereo(33.5, synth_impact(), synth_impact(), 0.28)
for i in range(14):
    ts = 33.65 + i * 0.12
    ch = synth_ui_click(1050 + i * 65)
    add_stereo(ts, ch * 0.95, ch * 1.05, 0.085)
add_stereo(34.65, synth_confirm_chime(), synth_confirm_chime(), 0.18)        # MCP sync card lock-in

add_stereo(41.1, synth_whoosh(0.45, True), synth_whoosh(0.45, True), 0.18)   # Act 8 Preview & Rollback + CLI
add_stereo(43.6, synth_ui_click(1700), synth_ui_click(1700), 0.22)           # Click "确认分发"
add_stereo(44.4, synth_confirm_chime(), synth_confirm_chime(), 0.30)         # Verified + snapshot saved chime!

# Finale monumental resonant impact at 47.0s
add_stereo(46.55, synth_whoosh(0.5, True), synth_whoosh(0.5, True), 0.20)
add_stereo(47.00, synth_impact(), synth_impact(), 0.45)
add_stereo(47.05, synth_confirm_chime(), synth_confirm_chime(), 0.24)


# ============================================================
# 6. MASTERING: Gentle stereo reverb tail + warm limiter + fade
# ============================================================
# Simple clean multi-tap stereo diffusion reverb
for delay_ms, fb in [(47, 0.18), (89, 0.14), (143, 0.10), (211, 0.07)]:
    d_n = int(delay_ms * SR / 1000.0)
    L[d_n:] += R[:-d_n] * fb
    R[d_n:] += L[:-d_n] * fb

# Clean fade-in (0.3s) and smooth cinematic fade-out (2.2s)
fade_in = int(0.25 * SR)
fade_out = int(2.2 * SR)
L[:fade_in] *= np.linspace(0, 1, fade_in)
R[:fade_in] *= np.linspace(0, 1, fade_in)
L[-fade_out:] *= np.linspace(1, 0, fade_out) ** 1.4
R[-fade_out:] *= np.linspace(1, 0, fade_out) ** 1.4

# Soft-clip master bus and normalize to -1.5 dBFS
L = soft_clip(L * 0.92, 1.15)
R = soft_clip(R * 0.92, 1.15)
peak = max(np.max(np.abs(L)), np.max(np.abs(R)), 1e-6)
norm = 0.84 / peak
L *= norm
R *= norm

out_path = "/Users/bb/orca/workspaces/基础/工程1/demo/soundtrack.wav"
interleaved = np.empty(N * 2, dtype=np.int16)
interleaved[0::2] = np.clip(L * 32767.0, -32767, 32767).astype(np.int16)
interleaved[1::2] = np.clip(R * 32767.0, -32767, 32767).astype(np.int16)

with wave.open(out_path, "wb") as wf:
    wf.setnchannels(2)
    wf.setsampwidth(2)
    wf.setframerate(SR)
    wf.writeframes(interleaved.tobytes())

print(f"Generated {out_path} ({DUR}s, {SR}Hz stereo, peak={peak:.3f})")
