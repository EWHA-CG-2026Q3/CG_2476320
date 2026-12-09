"""Procedural tileable packed-snow texture set (albedo, normal GL, AO, height).
All noise is periodic so the textures tile seamlessly."""
import numpy as np
from PIL import Image

N = 1024
rng = np.random.default_rng(2476320)
out = "/mnt/user-data/outputs/snowtex/"

def spectral_noise(N, f_lo, f_hi, power):
    """Periodic band-limited noise via FFT filtering of white noise."""
    w = rng.standard_normal((N, N))
    F = np.fft.fft2(w)
    fx = np.fft.fftfreq(N) * N
    fr = np.sqrt(fx[None, :] ** 2 + fx[:, None] ** 2)
    fr[0, 0] = 1
    filt = (fr ** -power) * ((fr >= f_lo) & (fr <= f_hi))
    n = np.real(np.fft.ifft2(F * filt))
    return (n - n.mean()) / n.std()

def worley(N, cells):
    """Periodic Worley (F1) noise: rounded clumps."""
    pts = rng.random((cells, cells, 2))
    ys, xs = np.mgrid[0:N, 0:N] / N * cells
    ci, cj = np.floor(ys).astype(int), np.floor(xs).astype(int)
    fy, fx = ys - ci, xs - cj
    d = np.full((N, N), 9.0)
    for di in (-1, 0, 1):
        for dj in (-1, 0, 1):
            p = pts[(ci + di) % cells, (cj + dj) % cells]
            dy = di + p[..., 0] - fy
            dx = dj + p[..., 1] - fx
            d = np.minimum(d, np.sqrt(dx * dx + dy * dy))
    return d

def blur(a, s):
    fx = np.fft.fftfreq(N)
    g = np.exp(-(fx[None, :] ** 2 + fx[:, None] ** 2) * (2 * np.pi * s) ** 2 / 2)
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))
# Height: clumps (Worley, inverted -> domes) + mid lumps + fine grain
clump_big = 1 - np.clip(worley(N, 10) / 0.75, 0, 1)
clump_small = 1 - np.clip(worley(N, 26) / 0.75, 0, 1)
lumps = spectral_noise(N, 2, 12, 1.0)
grain = spectral_noise(N, 60, 400, 0.5)

mask = np.clip(spectral_noise(N, 2, 6, 1.0) * 0.5 + 0.5, 0, 1)  # break uniformity
clumps = blur(clump_big ** 2, 2.5) * (0.4 + 0.6 * mask) + 0.5 * blur(clump_small ** 2, 1.5) * (1 - 0.5 * mask)
h = 0.45 * clumps + 0.40 * (lumps * 0.15 + 0.5) + 0.15 * (grain * 0.15 + 0.5)
h = (h - h.min()) / (h.max() - h.min())

# Normal (OpenGL, +Y up), periodic gradients
strength = 3.0
dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
nx, ny, nz = -dx, dy, np.ones_like(h)  # image rows go down -> flip for GL
l = np.sqrt(nx ** 2 + ny ** 2 + nz ** 2)
nrm = np.stack([nx / l, ny / l, nz / l], -1) * 0.5 + 0.5

# AO: height relative to periodic blurred height (cavities darker)
cav = h - blur(h, 18)
ao = np.clip(1 + cav * 1.4, 0.7, 1)

# Albedo: near-white snow, faint cool variation, slightly greyer in cavities
var = spectral_noise(N, 3, 30, 1.0) * 0.015
base = np.array([0.93, 0.95, 0.98])
alb = base[None, None, :] * (0.94 + 0.06 * ao[..., None]) + var[..., None] * np.array([1, 1, 0.6])
alb = np.clip(alb, 0, 1)

def save(a, name):
    Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(out + name)

save(alb, "Final_T_Snow_Albedo.png")
save(nrm, "Final_T_Snow_Normal.png")
save(ao, "Final_T_Snow_AO.png")
save(h, "Final_T_Snow_Height.png")

# Preview: lit tile 2x2 to check seams
L = np.array([0.5, 0.6, 0.62]); L /= np.linalg.norm(L)
n = nrm * 2 - 1
lit = np.clip((n @ L) * 0.6 + 0.4, 0, 1)[..., None] * alb * ao[..., None]
save(np.tile(lit, (2, 2, 1))[::2, ::2], "preview_lit_2x2.png")
print("done")
