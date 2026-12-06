#!/usr/bin/env python3
"""
summary_figure.py -- figure de synthese des coupes HemeLB (pour le README et le poster)

Entree : les fichiers texte produits par hemeXtract -X (ANUplane1.txt ... ANUplane5.txt).
Sortie : 2 images PNG
  - planes_step<N>.png : les coupes cote a cote au pas N, couleur = |vitesse| ;
  - cycle.png          : vitesse moyenne et pression moyenne de chaque coupe a chaque pas ecrit
                         (on voit le cycle cardiaque impose aux entrees/sorties).

Usage :
    python3 summary_figure.py ANUplane*.txt --step 40000 --out HemeLB/results/visu
"""
import argparse
import os
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


def lire(path):
    """Lit une sortie de hemeXtract -X : renvoie (tableau, taille de maille en m)."""
    voxel, skip = None, 0
    with open(path) as f:
        for i, line in enumerate(f):
            if line.startswith("# voxelsz="):
                voxel = float(line.split("=")[1])
            if line.startswith("step"):
                skip = i + 1
                break
    data = np.loadtxt(path, skiprows=skip, comments="#")
    return data, voxel


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("txt", nargs="+")
    ap.add_argument("--step", type=float, default=40000)
    ap.add_argument("--out", default="visu")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    coupes = []
    for path in a.txt:
        d, voxel = lire(path)
        nom = os.path.basename(path).split(".")[0]
        coupes.append((nom, d, voxel))

    # ---- figure 1 : les coupes au pas choisi ----
    fig, axes = plt.subplots(1, len(coupes), figsize=(4.5 * len(coupes), 4.5), layout="constrained")
    axes = np.atleast_1d(axes)
    vmax = max(np.sqrt((d[:, 4:7] ** 2).sum(1)).max() for _, d, _ in coupes)
    for ax, (nom, d, voxel) in zip(axes, coupes):
        m = d[:, 0] == a.step
        pos = np.rint(d[m, 1:4] / voxel).astype(int)        # positions en numeros de maille
        v = np.sqrt((d[m, 4:7] ** 2).sum(1))                # |vitesse|
        etendue = pos.max(0) - pos.min(0)
        h, w = sorted(np.argsort(etendue)[1:])              # les 2 axes ou la coupe s'etend le plus
        x, y = pos[:, h] - pos[:, h].min(), pos[:, w] - pos[:, w].min()
        img = np.full((y.max() + 1, x.max() + 1), np.nan)
        np.fmax.at(img, (y, x), v)
        im = ax.imshow(img, origin="lower", cmap="inferno", vmin=0, vmax=vmax)
        ax.set_title(nom)
        ax.set_xlabel("xyz"[h] + " (cells)")
        ax.set_ylabel("xyz"[w] + " (cells)")
    fig.colorbar(im, ax=list(axes), label="|velocity| (m/s)", shrink=0.8)
    fig.suptitle(f"HemeLB -- aneurysm cross-sections, step {int(a.step)}")
    fig.savefig(os.path.join(a.out, f"planes_step{int(a.step)}.png"), dpi=130)
    plt.close(fig)

    # ---- figure 2 : evolution au cours du cycle ----
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(11, 4))
    for nom, d, voxel in coupes:
        pas = np.unique(d[:, 0])
        v = np.sqrt((d[:, 4:7] ** 2).sum(1))
        ax1.plot(pas, [v[d[:, 0] == s].mean() for s in pas], "o-", label=nom)
        ax2.plot(pas, [d[d[:, 0] == s, 7].mean() for s in pas], "o-", label=nom)
    ax1.set_xlabel("time step")
    ax1.set_ylabel("mean |velocity| (m/s)")
    ax2.set_xlabel("time step")
    ax2.set_ylabel("mean pressure (mmHg)")
    ax1.legend()
    fig.suptitle("One cardiac cycle (0.8 s = 50 000 steps of 16 µs)")
    fig.tight_layout()
    fig.savefig(os.path.join(a.out, "cycle.png"), dpi=130)
    plt.close(fig)
    print("Figures ecrites dans", a.out)


if __name__ == "__main__":
    main()
