"""Original synthetic ambience. No recordings or external sample libraries used."""
from pathlib import Path
import wave
import numpy as np

RATE = 22050
ROOT = Path(__file__).resolve().parent.parent / "assets" / "audio"
RNG = np.random.default_rng(4107)


def lowpass(values, cutoff):
    frequencies = np.fft.rfftfreq(len(values), 1 / RATE)
    transfer = 1 / np.sqrt(1 + (frequencies / cutoff) ** 4)
    return np.fft.irfft(np.fft.rfft(values) * transfer, n=len(values))


def noise(count, cutoff):
    return lowpass(RNG.normal(0, 1, count), cutoff)


def seam_loop(stereo, overlap=0.7):
    # Equal-power crossfade the end over the beginning; resulting loop is seamless.
    n = int(overlap * RATE)
    fade = np.linspace(0, np.pi / 2, n)[:, None]
    joined = stereo[-n:] * np.cos(fade) + stereo[:n] * np.sin(fade)
    return np.concatenate((joined, stereo[n:-n]), axis=0)


def save(name, samples, rms):
    samples = np.asarray(samples)
    if samples.ndim == 1:
        samples = samples[:, None]
    samples -= samples.mean(axis=0)
    samples *= rms / np.sqrt(np.mean(samples**2))
    peak = float(np.max(np.abs(samples)))
    if peak > 0.8:
        samples *= 0.8 / peak
    pcm = np.round(samples * 32767).astype("<i2")
    with wave.open(str(ROOT / name), "wb") as stream:
        stream.setnchannels(samples.shape[1])
        stream.setsampwidth(2)
        stream.setframerate(RATE)
        stream.writeframes(pcm.tobytes())
    print(f"{name}: {len(samples)/RATE:.2f}s, peak {np.max(abs(samples)):.3f}, RMS {np.sqrt(np.mean(samples**2)):.3f}")


def rain():
    count = RATE * 19
    t = np.arange(count) / RATE
    channels = []
    common = noise(count, 3400)
    for side in range(2):
        bed = 0.7 * noise(count, 5700) + 0.25 * common
        bed -= 0.85 * lowpass(bed, 380)
        bed *= 0.82 + 0.11 * np.sin(t * 0.51 + side * 0.8) + 0.05 * np.sin(t * 1.22)
        for _ in range(190):
            length = RNG.integers(180, 1500)
            start = RNG.integers(0, count - length)
            x = np.arange(length) / RATE
            envelope = (1 - np.exp(-x * 1100)) * np.exp(-x * RNG.uniform(55, 120))
            splash = noise(length, RNG.uniform(2000, 6500)) * envelope
            bed[start:start+length] += splash * RNG.uniform(0.2, 0.65)
        channels.append(bed)
    save("rain.wav", seam_loop(np.column_stack(channels)), 0.115)


def wind():
    count = RATE * 23
    t = np.arange(count) / RATE
    channels = []
    common = noise(count, 360)
    for side in range(2):
        bed = common * 0.7 + noise(count, 700) * 0.3
        bed -= lowpass(bed, 48)
        bed *= 0.65 + 0.25 * np.sin(t * 0.3 + side * 0.4) ** 2
        bed += 0.006 * np.sin(2 * np.pi * 137 * t + 0.6 * np.sin(t * 0.4))
        channels.append(bed)
    save("wind.wav", seam_loop(np.column_stack(channels)), 0.15)


def footsteps():
    for i in range(3):
        count = int(RATE * 0.34)
        t = np.arange(count) / RATE
        impact = np.sin(2 * np.pi * (92 - 60 * t) * t) * np.exp(-t * 38) * (1 - np.exp(-t * 650))
        crunch = noise(count, 2700) * np.exp(-t * 28) * (1 - np.exp(-t * 280))
        splash = noise(count, 4900) * np.exp(-t * 17) * (1 - np.exp(-t * 80))
        shoe = impact * 0.65 + crunch * 0.7 + splash * 0.23
        shoe *= np.minimum(1, (0.34 - t) / 0.025)
        save(f"wet_step_{i}.wav", shoe, 0.16)


def distant():
    count = int(RATE * 4.8)
    t = np.arange(count) / RATE
    envelope = np.sin(np.pi * t / t[-1]) ** 2
    breath = noise(count, 900) * 0.11
    # A loose sheet of metal bending in gusts, softened by distance.
    resonance = np.zeros(count)
    for frequency, gain in [(118, 0.21), (181, 0.17), (273, 0.11), (411, 0.05)]:
        phase = 2 * np.pi * frequency * t + 4 * np.sin(t * 1.7) + 0.4 * np.sin(t * 13)
        resonance += np.sin(phase) * gain
    sample = (breath + resonance * (0.6 + 0.4 * np.sin(t * 2.8))) * envelope
    left = lowpass(sample, 1000)
    right = np.roll(left, 270) * 0.67
    right[:270] = 0
    save("distant_creak.wav", np.column_stack((left, right)), 0.17)


ROOT.mkdir(parents=True, exist_ok=True)
rain()
wind()
footsteps()
distant()
