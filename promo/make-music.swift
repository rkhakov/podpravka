// Procedural 30 s promo soundtrack for Podpravka. 120 BPM, 4/4, F major, I–V–vi–IV (F–C–Dm–Bb).
// Build: swiftc -O make-music.swift -o /tmp/make-music && /tmp/make-music [out.wav]
import Foundation

let SR = 48000.0
let N = Int(30.0 * SR)
let beat = 0.5, bar = 2.0

@inline(__always) func mtof(_ m: Double) -> Double { 440 * pow(2, (m - 69) / 12) }
@inline(__always) func idx(_ t: Double) -> Int { max(0, min(N, Int((t * SR).rounded()))) }

struct Rng {
    var s: UInt64
    mutating func next() -> Double {
        s ^= s << 13; s ^= s >> 7; s ^= s << 17
        return Double(s >> 11) / Double(UInt64(1) << 53) * 2 - 1
    }
}

struct Stereo {
    var l = [Double](repeating: 0, count: N)
    var r = [Double](repeating: 0, count: N)
}

@inline(__always) func panGains(_ p: Double) -> (Double, Double) {
    let a = (p + 1) * .pi / 4
    return (cos(a) * 1.41421356, sin(a) * 1.41421356)
}

// Zavalishin TPT state-variable filter.
struct SVF {
    var ic1 = 0.0, ic2 = 0.0
    @inline(__always) mutating func run(_ x: Double, _ fc: Double, _ q: Double) -> (lp: Double, bp: Double, hp: Double) {
        let g = tan(.pi * min(max(fc, 20), SR * 0.45) / SR), k = 1 / q
        let a1 = 1 / (1 + g * (g + k)), a2 = g * a1, a3 = g * a2
        let v3 = x - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1; ic2 = 2 * v2 - ic2
        return (v2, v1, x - k * v1 - v2)
    }
}

@inline(__always) func blep(_ t: Double, _ dt: Double) -> Double {
    if t < dt { let x = t / dt; return x + x - x * x - 1 }
    if t > 1 - dt { let x = (t - 1) / dt; return x * x + x + x + 1 }
    return 0
}

struct Saw {
    var ph: Double
    @inline(__always) mutating func tick(_ f: Double) -> Double {
        let dt = f / SR
        let y = 2 * ph - 1 - blep(ph, dt)
        ph += dt; if ph >= 1 { ph -= 1 }
        return y
    }
}

/// ADSR with a quadratic release starting from the level reached at `dur`.
@inline(__always) func adsr(_ t: Double, _ dur: Double, _ a: Double, _ d: Double, _ s: Double, _ r: Double) -> Double {
    func ads(_ t: Double) -> Double { t < a ? t / a : (t < a + d ? 1 - (1 - s) * (t - a) / d : s) }
    if t < 0 { return 0 }
    if t <= dur { return ads(t) }
    let x = (t - dur) / r
    return x >= 1 ? 0 : ads(dur) * (1 - x) * (1 - x)
}

var rng = Rng(s: 0x9E3779B97F4A7C15)

// MARK: - Instruments

func supersaw(_ b: inout Stereo, t0: Double, dur: Double, midi: Double, amp: Double,
              a: Double, d: Double, s: Double, r: Double, q: Double = 0.75,
              cutoff: (Double, Double) -> Double) {
    let voices = 7, f0 = mtof(midi)
    var osc = (0..<voices).map { _ in Saw(ph: (rng.next() + 1) / 2) }
    let det = (0..<voices).map { v -> Double in
        let x = Double(v) / Double(voices - 1) * 2 - 1
        return pow(2, x * abs(x).squareRoot() * 0.24 / 12)
    }
    let g = (0..<voices).map { v in panGains((Double(v) / Double(voices - 1) * 2 - 1) * 0.85) }
    var fl = SVF(), fr = SVF()
    let norm = amp / Double(voices).squareRoot()
    for i in idx(t0)..<idx(t0 + dur + r) {
        let t = Double(i) / SR - t0
        var L = 0.0, R = 0.0
        for v in 0..<voices { let y = osc[v].tick(f0 * det[v]); L += y * g[v].0; R += y * g[v].1 }
        let fc = cutoff(t, t + t0), e = adsr(t, dur, a, d, s, r) * norm
        b.l[i] += fl.run(L, fc, q).lp * e
        b.r[i] += fr.run(R, fc, q).lp * e
    }
}

func bassNote(_ b: inout Stereo, t0: Double, dur: Double, midi: Double, amp: Double) {
    let f = mtof(midi)
    var s1 = Saw(ph: 0), s2 = Saw(ph: 0.3), flt = SVF()
    var sub = 0.0
    for i in idx(t0)..<idx(t0 + dur + 0.04) {
        let t = Double(i) / SR - t0
        let raw = s1.tick(f * 0.997) * 0.5 + s2.tick(f * 1.003) * 0.5
        let y = flt.run(raw, 180 + 1700 * exp(-t / 0.07), 1.3).lp
        let x = tanh(1.6 * (y + sin(2 * .pi * sub) * 0.9))
        sub += f / SR
        let e = adsr(t, dur, 0.003, 0.12, 0.75, 0.04) * amp
        b.l[i] += x * e; b.r[i] += x * e
    }
}

func pluck(_ b: inout Stereo, t0: Double, midi: Double, amp: Double, pan: Double, bright: Double) {
    let f = mtof(midi)
    var s1 = Saw(ph: 0), s2 = Saw(ph: 0.5), flt = SVF()
    let (gl, gr) = panGains(pan)
    for i in idx(t0)..<idx(t0 + 0.7) {
        let t = Double(i) / SR - t0
        let s = s1.tick(f), p = s - s2.tick(f)
        let y = flt.run(0.6 * s + 0.4 * p, 350 + bright * 6000 * exp(-t / 0.06), 1.1).lp
        let e = min(1, t / 0.001) * exp(-t / 0.18) * (1 - t / 0.7) * amp
        b.l[i] += y * e * gl; b.r[i] += y * e * gr
    }
}

func leadNote(_ b: inout Stereo, t0: Double, dur: Double, midi: Double, amp: Double, pan: Double = 0) {
    let f = mtof(midi)
    var s1 = Saw(ph: 0), s2 = Saw(ph: 0.37), s3 = Saw(ph: 0.71), flt = SVF()
    let (gl, gr) = panGains(pan)
    for i in idx(t0)..<idx(t0 + dur + 0.12) {
        let t = Double(i) / SR - t0
        let vib = pow(2, sin(2 * .pi * 5.5 * t) * 0.12 * min(1, max(0, t - 0.18) / 0.2) / 12)
        let fv = f * vib
        let raw = s1.tick(fv * 1.0046) * 0.4 + s2.tick(fv / 1.0046) * 0.4 + s3.tick(fv * 2) * 0.2
        let y = flt.run(raw, 1300 + 4200 * exp(-t / 0.22), 0.9).lp
        let e = adsr(t, dur, 0.006, 0.25, 0.7, 0.12) * amp
        b.l[i] += y * e * gl; b.r[i] += y * e * gr
    }
}

func bell(_ b: inout Stereo, t0: Double, midi: Double, amp: Double, pan: Double) {
    let f = mtof(midi), (gl, gr) = panGains(pan)
    for i in idx(t0)..<idx(t0 + 1.6) {
        let t = Double(i) / SR - t0
        let m = sin(2 * .pi * f * 3.5 * t) * 1.8 * exp(-t / 0.12)
        let y = sin(2 * .pi * f * t + m) * min(1, t / 0.002) * exp(-t / 0.45) * (1 - t / 1.6) * amp
        b.l[i] += y * gl; b.r[i] += y * gr
    }
}

func kick(_ b: inout Stereo, t0: Double, amp: Double, len: Double = 0.42, f0: Double = 170, f1: Double = 46,
          pdecay: Double = 0.035) {
    var ph = 0.0, hp = SVF()
    for i in idx(t0)..<idx(t0 + len) {
        let t = Double(i) / SR - t0
        let f = f1 + (f0 - f1) * exp(-t / pdecay)
        ph += f / SR
        let body = sin(2 * .pi * ph) * exp(-t / (len * 0.45)) * (1 - t / len)
        let click = hp.run(rng.next(), 3000, 0.7).hp * exp(-t / 0.0025) * 0.5
        let y = tanh(1.8 * (body + click)) * amp
        b.l[i] += y; b.r[i] += y
    }
}

func clap(_ b: inout Stereo, t0: Double, amp: Double) {
    var fl = SVF(), fr = SVF()
    for i in idx(t0)..<idx(t0 + 0.45) {
        let t = Double(i) / SR - t0
        var e = 0.0
        for k in 0..<3 { let dt = t - Double(k) * 0.011; if dt >= 0 { e += exp(-dt / 0.004) * 0.8 } }
        if t > 0.022 { e += exp(-(t - 0.022) / 0.11) }
        e *= (1 - t / 0.45) * amp
        b.l[i] += fl.run(rng.next(), 1250, 1.3).bp * e * 2
        b.r[i] += fr.run(rng.next(), 1350, 1.3).bp * e * 2
    }
}

func snare(_ b: inout Stereo, t0: Double, amp: Double) {
    var fl = SVF(), fr = SVF()
    for i in idx(t0)..<idx(t0 + 0.3) {
        let t = Double(i) / SR - t0
        let fade = 1 - t / 0.3
        let tone = sin(2 * .pi * 190 * t) * exp(-t / 0.05) * 0.5
        let en = exp(-t / 0.09) * fade
        b.l[i] += (fl.run(rng.next(), 2200, 0.6).bp * 1.6 * en + tone * fade) * amp
        b.r[i] += (fr.run(rng.next(), 2000, 0.6).bp * 1.6 * en + tone * fade) * amp
    }
}

func hat(_ b: inout Stereo, t0: Double, amp: Double, decay: Double, pan: Double) {
    var f = SVF(), (gl, gr) = panGains(pan)
    let len = decay * 7
    for i in idx(t0)..<idx(t0 + len) {
        let t = Double(i) / SR - t0
        let y = f.run(rng.next(), 8000, 0.8).hp * exp(-t / decay) * (1 - t / len) * amp
        b.l[i] += y * gl; b.r[i] += y * gr
    }
}

func crash(_ b: inout Stereo, t0: Double, amp: Double, decay: Double = 1.2) {
    var fl = SVF(), fr = SVF()
    let len = decay * 4
    for i in idx(t0)..<idx(t0 + len) {
        let t = Double(i) / SR - t0
        let e = min(1, t / 0.002) * exp(-t / decay) * (1 - t / len) * amp
        b.l[i] += fl.run(rng.next(), 3500, 0.6).hp * e
        b.r[i] += fr.run(rng.next(), 3500, 0.6).hp * e
    }
}

/// Noise riser: band-pass sweeping lo→hi, amplitude rising, ends exactly at t1.
func riser(_ b: inout Stereo, t0: Double, t1: Double, amp: Double, lo: Double = 300, hi: Double = 9000) {
    var fl = SVF(), fr = SVF()
    for i in idx(t0)..<idx(t1) {
        let x = (Double(i) / SR - t0) / (t1 - t0)
        let fc = lo * pow(hi / lo, x)
        let e = x * x * min(1, (t1 - Double(i) / SR) / 0.01) * amp
        b.l[i] += fl.run(rng.next(), fc, 1.6).bp * e
        b.r[i] += fr.run(rng.next(), fc * 1.07, 1.6).bp * e
    }
}

/// Rising pitched saw sweep.
func sweep(_ b: inout Stereo, t0: Double, t1: Double, amp: Double, f0: Double, f1: Double) {
    var s1 = Saw(ph: 0), s2 = Saw(ph: 0.5), fl = SVF()
    for i in idx(t0)..<idx(t1) {
        let x = (Double(i) / SR - t0) / (t1 - t0)
        let f = f0 * pow(f1 / f0, x)
        let y = fl.run(s1.tick(f * 1.01) + s2.tick(f / 1.01), f * 2.5, 2).lp
        let e = pow(x, 1.5) * min(1, (t1 - Double(i) / SR) / 0.01) * amp
        b.l[i] += y * e * 0.8; b.r[i] += y * e
    }
}

func subDrop(_ b: inout Stereo, t0: Double, amp: Double, dur: Double = 1.8) {
    var ph = 0.0
    for i in idx(t0)..<idx(t0 + dur) {
        let t = Double(i) / SR - t0
        ph += (32 + 60 * exp(-t / 0.35)) / SR
        let y = sin(2 * .pi * ph) * min(1, t / 0.004) * exp(-t / 0.7) * (1 - t / dur) * amp
        b.l[i] += y; b.r[i] += y
    }
}

/// One-second snare roll accelerating 8ths → 16ths → 32nds into t0+1.
func roll(_ b: inout Stereo, t0: Double, amp: Double) {
    let hits = [0, 0.25, 0.5, 0.625, 0.75, 0.8125, 0.875, 0.9375]
    for h in hits { snare(&b, t0: t0 + h, amp: amp * (0.35 + 0.65 * h)) }
}

// MARK: - Effects

func reverb(_ x: Stereo) -> Stereo {
    let scale = SR / 44100
    let combs = [1557, 1617, 1491, 1422, 1277, 1356, 1188, 1116]
    let aps = [556, 441, 341, 225]
    var out = Stereo()
    for ch in 0..<2 {
        let input = ch == 0 ? x.l : x.r
        let spread = ch == 0 ? 0 : 23
        var cb = combs.map { [Double](repeating: 0, count: Int(Double($0 + spread) * scale)) }
        var cp = [Int](repeating: 0, count: combs.count), cs = [Double](repeating: 0, count: combs.count)
        var ab = aps.map { [Double](repeating: 0, count: Int(Double($0 + spread) * scale)) }
        var ap = [Int](repeating: 0, count: aps.count)
        var y = [Double](repeating: 0, count: N)
        for i in 0..<N {
            let inp = input[i] * 0.015
            var acc = 0.0
            for c in 0..<cb.count {
                let o = cb[c][cp[c]]
                cs[c] = o * 0.7 + cs[c] * 0.3
                cb[c][cp[c]] = inp + cs[c] * 0.86
                cp[c] += 1; if cp[c] == cb[c].count { cp[c] = 0 }
                acc += o
            }
            for a in 0..<ab.count {
                let bo = ab[a][ap[a]]
                let o = -acc + bo
                ab[a][ap[a]] = acc + bo * 0.5
                ap[a] += 1; if ap[a] == ab[a].count { ap[a] = 0 }
                acc = o
            }
            y[i] = acc * 3
        }
        if ch == 0 { out.l = y } else { out.r = y }
    }
    return out
}

/// Ping-pong delay (dotted 8th), wet only, with a low-passed feedback path.
func pingPong(_ x: Stereo, time: Double, fb: Double) -> Stereo {
    let D = Int(time * SR)
    var bl = [Double](repeating: 0, count: D), br = bl
    var p = 0, lpL = 0.0, lpR = 0.0
    var out = Stereo()
    for i in 0..<N {
        let dl = bl[p], dr = br[p]
        lpL += 0.35 * (dr - lpL); lpR += 0.35 * (dl - lpR)
        bl[p] = (x.l[i] + x.r[i]) * 0.5 + lpL * fb
        br[p] = lpR * fb
        p += 1; if p == D { p = 0 }
        out.l[i] = dl; out.r[i] = dr
    }
    return out
}

// MARK: - Arrangement

var drums = Stereo(), pads = Stereo(), bass = Stereo(), lead = Stereo(), arp = Stereo(), fx = Stereo(), send = Stereo()
var duck = [Double](repeating: 1, count: N)

func sidechain(_ t0: Double, depth: Double, len: Double = 0.3) {
    for i in idx(t0)..<idx(t0 + len) {
        let t = Double(i) / SR - t0
        let x = 1 - t / len
        duck[i] = min(duck[i], 1 - depth * min(1, t / 0.004) * x * x)
    }
}

func impact(_ t0: Double, big: Bool) {
    kick(&drums, t0: t0, amp: 1.0, len: big ? 1.0 : 0.8, f0: 210, f1: 40, pdecay: 0.06)
    subDrop(&drums, t0: t0, amp: 0.75, dur: big ? 2.0 : 1.8)
    crash(&drums, t0: t0, amp: 0.5, decay: 1.3)
    crash(&send, t0: t0, amp: 0.3, decay: 1.3)
    sidechain(t0, depth: 0.9, len: 0.7)
}

// Chords (voicing, bass root). Groove loop: I–V–vi–IV in F major.
let F = ([53.0, 57, 60, 65], 41.0), C = ([52.0, 55, 60, 64], 36.0)
let Dm = ([53.0, 57, 62, 65], 38.0), Bb = ([53.0, 58, 62, 65], 34.0)
let loop = [F, C, Dm, Bb]

// Lead hook (beat offset, length in beats, midi) per chord of the loop.
let hook: [[(Double, Double, Double)]] = [
    [(0, 0.5, 81), (0.5, 0.5, 84), (1, 0.5, 81), (1.5, 0.5, 79), (2, 1, 77), (3, 0.5, 79), (3.5, 0.5, 81)],
    [(0, 0.75, 79), (0.75, 0.75, 76), (1.5, 1.5, 72), (3, 0.5, 76), (3.5, 0.5, 79)],
    [(0, 0.5, 81), (0.5, 0.5, 84), (1, 0.5, 86), (1.5, 0.5, 84), (2, 1, 81), (3, 0.5, 79), (3.5, 0.5, 77)],
    [(0, 1.5, 79), (1.5, 0.5, 77), (2, 0.5, 74), (2.5, 1.5, 77)],
]
let arpOrder = [0, 1, 2, 3, 1, 2, 3, 2]

// Intro 0–4: tense filtered pad (Dm → Bb → Csus4 → C), plucky arp, riser, sweep, snare roll.
let introCut: (Double, Double) -> Double = { _, tg in 300 * pow(14, tg / 4) }
let intro: [([Double], Double, Double)] = [
    ([50, 57, 62, 65], 0.0, 2.0), ([50, 58, 62, 65], 2.0, 1.0),
    ([48, 55, 60, 65], 3.0, 0.5), ([48, 55, 60, 64], 3.5, 0.5),
]
for (k, (notes, t0, dur)) in intro.enumerated() {
    for m in notes {
        supersaw(&pads, t0: t0, dur: dur - 0.03, midi: m, amp: 0.11, a: k == 0 ? 0.6 : 0.02, d: 0.1, s: 1, r: 0.03,
                 q: 1.6, cutoff: introCut)
    }
}
for n in 0..<32 {
    let t = Double(n) * 0.125
    let chord = t < 2 ? intro[0].0 : (t < 3 ? intro[1].0 : (t < 3.5 ? intro[2].0 : intro[3].0))
    pluck(&arp, t0: t, midi: chord[arpOrder[n % 8]] + 12, amp: 0.10 + 0.12 * t / 4, pan: n % 2 == 0 ? -0.45 : 0.45,
          bright: 0.25 + 0.75 * t / 4)
}
for n in 0..<8 { hat(&drums, t0: 2.0 + Double(n) * 0.25, amp: 0.05 + 0.03 * Double(n) / 8, decay: 0.03, pan: 0.2) }
riser(&fx, t0: 0.5, t1: 4.0, amp: 0.55)
sweep(&fx, t0: 1.0, t1: 4.0, amp: 0.10, f0: 90, f1: 1400)
roll(&drums, t0: 3.0, amp: 0.45)
roll(&send, t0: 3.0, amp: 0.2)

// 4.0: logo hit.
impact(4.0, big: false)

// Groove 4–24 (bars 3–12) and peak 24–28 (bars 13–14).
for b in 2..<14 {
    let t0 = Double(b) * bar
    let peak = b >= 12
    let (voicing, root) = loop[(b - 2) % 4]
    let li = (b - 2) % 4

    // Pads: sustained supersaw chords, sidechain-pumped later.
    let padCut: (Double, Double) -> Double = { t, _ in (peak ? 3200 : 2200) + 1500 * exp(-t / 0.3) }
    for m in voicing {
        supersaw(&pads, t0: t0, dur: bar - 0.06, midi: m, amp: peak ? 0.12 : 0.10, a: 0.01, d: 0.3, s: 0.8, r: 0.08,
                 cutoff: padCut)
    }
    if peak { supersaw(&pads, t0: t0, dur: bar - 0.06, midi: voicing[0] + 12, amp: 0.07, a: 0.01, d: 0.3, s: 0.8, r: 0.08,
                       cutoff: padCut) }

    // Bouncy bass: downbeat, offbeat 8ths, octave pops.
    let bassPat: [(Double, Double, Double)] = [(0, 0.4, 0), (0.5, 0.4, 0), (1.5, 0.4, 0), (1.75, 0.2, 12),
                                               (2.5, 0.4, 0), (3.0, 0.2, 0), (3.5, 0.4, 0), (3.75, 0.2, 12)]
    for (o, l, oct) in bassPat { bassNote(&bass, t0: t0 + o * beat, dur: l * beat, midi: root + oct, amp: 0.42) }

    // Arp under everything (quieter once the hook is established).
    let arpAmp = peak ? 0.12 : (b < 6 ? 0.11 : 0.07)
    for n in 0..<16 {
        pluck(&arp, t0: t0 + Double(n) * 0.125, midi: voicing[arpOrder[n % 8]] + 12, amp: arpAmp,
              pan: n % 2 == 0 ? -0.5 : 0.5, bright: 0.8)
    }

    // Lead hook; harmony a third/sixth below from bar 9, octave double at the peak.
    for (o, l, m) in hook[li] {
        leadNote(&lead, t0: t0 + o * beat, dur: l * beat - 0.02, midi: m, amp: 0.20)
        if b >= 8 && !peak { leadNote(&lead, t0: t0 + o * beat, dur: l * beat - 0.02, midi: m - 12, amp: 0.08, pan: -0.3) }
        if peak { leadNote(&lead, t0: t0 + o * beat, dur: l * beat - 0.02, midi: m + 12, amp: 0.09, pan: 0.3) }
    }

    // Drums.
    for k in 0..<4 {
        let t = t0 + Double(k) * beat
        let dropped = t >= 15.0 && t < 16.0
        if t != 4.0 && !dropped {
            kick(&drums, t0: t, amp: 0.95)
            sidechain(t, depth: 0.75)
        }
        if (k == 1 || k == 3) && !dropped && t != 27.5 {
            clap(&drums, t0: t, amp: 0.55); clap(&send, t0: t, amp: 0.35)
        }
        hat(&drums, t0: t + 0.25, amp: 0.13, decay: 0.05, pan: 0.25)
        if peak || b >= 8 {
            hat(&drums, t0: t + 0.125, amp: 0.05, decay: 0.02, pan: -0.3)
            hat(&drums, t0: t + 0.375, amp: 0.05, decay: 0.02, pan: -0.3)
        }
    }

    // Scene accent on every bar downbeat after the logo bar.
    if b >= 3 { bell(&lead, t0: t0, midi: voicing.last! + 24, amp: 0.07, pan: b % 2 == 0 ? 0.4 : -0.4) }
}

// Lift at 14–16: kick drops 15–16, riser + snare roll into 16, crash on 16 and at the peak 24.
riser(&fx, t0: 14.5, t1: 16.0, amp: 0.35, lo: 600)
roll(&drums, t0: 15.0, amp: 0.3)
crash(&drums, t0: 8.0, amp: 0.2)
crash(&drums, t0: 16.0, amp: 0.35); crash(&send, t0: 16.0, amp: 0.2)
crash(&drums, t0: 24.0, amp: 0.4); crash(&send, t0: 24.0, amp: 0.2)

// Peak build into 28.
riser(&fx, t0: 24.0, t1: 28.0, amp: 0.5)
sweep(&fx, t0: 26.0, t1: 28.0, amp: 0.08, f0: 150, f1: 2400)
for n in 0..<4 { snare(&drums, t0: 26.0 + Double(n) * 0.25, amp: 0.15 + 0.05 * Double(n)) }
roll(&drums, t0: 27.0, amp: 0.45)
roll(&send, t0: 27.0, amp: 0.2)

// 28.0: final hit + sustained F(add9) ring-out.
impact(28.0, big: true)
let finalCut: (Double, Double) -> Double = { t, _ in 900 + 4000 * exp(-t / 0.4) }
for m in [53.0, 57, 60, 65, 67, 69, 72] {
    supersaw(&pads, t0: 28.0, dur: 1.0, midi: m, amp: 0.10, a: 0.005, d: 0.6, s: 0.7, r: 0.95, cutoff: finalCut)
    supersaw(&send, t0: 28.0, dur: 1.0, midi: m, amp: 0.08, a: 0.005, d: 0.6, s: 0.7, r: 0.95, cutoff: finalCut)
}
bassNote(&bass, t0: 28.0, dur: 1.2, midi: 41, amp: 0.4)
leadNote(&lead, t0: 28.0, dur: 1.0, midi: 77, amp: 0.18)
bell(&lead, t0: 28.0, midi: 89, amp: 0.12, pan: -0.3)
bell(&lead, t0: 28.05, midi: 96, amp: 0.08, pan: 0.3)

// MARK: - Mix

let leadDelay = pingPong(lead, time: 0.375, fb: 0.4)
for i in 0..<N {
    send.l[i] += lead.l[i] * 0.3 + pads.l[i] * 0.12 + arp.l[i] * 0.25 + fx.l[i] * 0.2
    send.r[i] += lead.r[i] * 0.3 + pads.r[i] * 0.12 + arp.r[i] * 0.25 + fx.r[i] * 0.2
}
let verb = reverb(send)

var L = [Double](repeating: 0, count: N), R = L
for i in 0..<N {
    let d = duck[i], dBass = 1 - (1 - d) * 0.8
    L[i] = drums.l[i] + bass.l[i] * dBass + pads.l[i] * d + arp.l[i] * (0.5 + 0.5 * d) + lead.l[i] + leadDelay.l[i] * 0.22
        + fx.l[i] + verb.l[i] * 0.9
    R[i] = drums.r[i] + bass.r[i] * dBass + pads.r[i] * d + arp.r[i] * (0.5 + 0.5 * d) + lead.r[i] + leadDelay.r[i] * 0.22
        + fx.r[i] + verb.r[i] * 0.9
}

// DC blocker, glue saturation, end fade, normalize to -1 dBFS.
func dcBlock(_ x: inout [Double]) {
    var x1 = 0.0, y1 = 0.0
    for i in 0..<x.count { let y = x[i] - x1 + 0.9995 * y1; x1 = x[i]; y1 = y; x[i] = y }
}
dcBlock(&L); dcBlock(&R)
var peak = zip(L, R).reduce(0.0) { max($0, abs($1.0), abs($1.1)) }
let drive = 1.5, pre = 1 / peak
for i in 0..<N {
    let t = Double(i) / SR
    let fadeIn = min(1, t / 0.003)
    let fadeOut = t < 28.4 ? 1 : 0.5 * (1 + cos(.pi * min(1, (t - 28.4) / 1.6)))
    L[i] = tanh(drive * L[i] * pre) / tanh(drive) * fadeIn * fadeOut
    R[i] = tanh(drive * R[i] * pre) / tanh(drive) * fadeIn * fadeOut
}
peak = zip(L, R).reduce(0.0) { max($0, abs($1.0), abs($1.1)) }
let target = pow(10, -1.0 / 20) / peak
for i in 0..<N { L[i] *= target; R[i] *= target }

// MARK: - Write 16-bit WAV

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1]
    : "/Users/rkhakov/Developer/podpravka/promo/music.wav"
var data = Data()
func le<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
data.append(contentsOf: Array("RIFF".utf8)); le(UInt32(36 + N * 4))
data.append(contentsOf: Array("WAVEfmt ".utf8)); le(UInt32(16)); le(UInt16(1)); le(UInt16(2))
le(UInt32(48000)); le(UInt32(48000 * 4)); le(UInt16(4)); le(UInt16(16))
data.append(contentsOf: Array("data".utf8)); le(UInt32(N * 4))
var pcm = [Int16](repeating: 0, count: N * 2)
for i in 0..<N {
    pcm[2 * i] = Int16(max(-32767, min(32767, (L[i] * 32767).rounded())))
    pcm[2 * i + 1] = Int16(max(-32767, min(32767, (R[i] * 32767).rounded())))
}
pcm.withUnsafeBytes { data.append(contentsOf: $0) }
do { try data.write(to: URL(fileURLWithPath: outPath)) } catch {
    FileHandle.standardError.write("write failed: \(error)\n".data(using: .utf8)!); exit(1)
}

// MARK: - Report

func db(_ x: Double) -> String { String(format: "%6.1f", 20 * log10(max(x, 1e-9))) }
print("wrote \(outPath): \(Double(N) / SR) s, 48000 Hz, 2 ch, 16-bit")
print(String(repeating: "-", count: 44))
print(" bar  time        peak dBFS   RMS dBFS")
for b in 0..<15 {
    var pk = 0.0, sq = 0.0
    let r = idx(Double(b) * bar)..<idx(Double(b + 1) * bar)
    for i in r { pk = max(pk, abs(L[i]), abs(R[i])); sq += L[i] * L[i] + R[i] * R[i] }
    let rms = (sq / Double(2 * r.count)).squareRoot()
    print(String(format: " %2d  %4.1f-%4.1f   ", b + 1, Double(b) * bar, Double(b + 1) * bar) + db(pk) + "     " + db(rms))
}
func window(_ a: Double, _ b: Double) -> String {
    var pk = 0.0, sq = 0.0
    let r = idx(a)..<idx(b)
    for i in r { pk = max(pk, abs(L[i]), abs(R[i])); sq += L[i] * L[i] + R[i] * R[i] }
    return "peak " + db(pk) + "  RMS " + db((sq / Double(2 * r.count)).squareRoot())
}
print(String(format: "3.90-4.00 s (pre-hit):   ") + window(3.9, 4.0))
print(String(format: "4.00-4.10 s (logo hit):  ") + window(4.0, 4.1))
print(String(format: "15.0-16.0 s (kick drop): ") + window(15.0, 16.0))
print(String(format: "28.0-28.1 s (final hit): ") + window(28.0, 28.1))
print(String(format: "29.9-30.0 s (tail):      ") + window(29.9, 30.0))
let dcL = L.reduce(0, +) / Double(N), dcR = R.reduce(0, +) / Double(N)
print(String(format: "DC offset L %.2e  R %.2e", dcL, dcR))
