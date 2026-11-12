"""Shared chart style, so every figure in the project looks the same.

Colours come from a colour-blind-validated categorical palette and are always
used in the same order: blue = slot 1, orange = slot 2, aqua = slot 3.
"""

from __future__ import annotations

from pathlib import Path

import matplotlib as mpl
import matplotlib.pyplot as plt

FIG_DIR = Path(__file__).resolve().parents[1] / "reports" / "figures"

SURFACE = "#fcfcfb"
TEXT_PRIMARY = "#0b0b0b"
TEXT_SECONDARY = "#52514e"
GRID = "#e4e3df"
NEUTRAL = "#9a9890"

BLUE = "#2a78d6"    # slot 1
ORANGE = "#eb6834"  # slot 2
AQUA = "#1baf7a"    # slot 3

# Outcome colours are fixed everywhere in the project.
NO_DISEASE = BLUE
DISEASE = ORANGE


def apply_style() -> None:
    mpl.rcParams.update({
        "figure.facecolor": SURFACE,
        "axes.facecolor": SURFACE,
        "savefig.facecolor": SURFACE,
        "figure.dpi": 110,
        "savefig.dpi": 160,
        "font.family": "sans-serif",
        "font.size": 10.5,
        "text.color": TEXT_PRIMARY,
        "axes.labelcolor": TEXT_SECONDARY,
        "axes.titlesize": 13,
        "axes.titleweight": "bold",
        "axes.titlelocation": "left",
        "axes.titlepad": 14,
        "axes.edgecolor": GRID,
        "axes.linewidth": 1.0,
        "axes.spines.top": False,
        "axes.spines.right": False,
        "axes.spines.left": False,
        "axes.grid": True,
        "axes.grid.axis": "y",
        "axes.axisbelow": True,
        "grid.color": GRID,
        "grid.linewidth": 0.8,
        "xtick.color": TEXT_SECONDARY,
        "ytick.color": TEXT_SECONDARY,
        "xtick.major.size": 0,
        "ytick.major.size": 0,
        "legend.frameon": False,
        "legend.fontsize": 10,
        "lines.linewidth": 2,
    })


def subtitle(ax: plt.Axes, text: str) -> None:
    """Grey one-line subtitle placed under the axes title."""
    ax.text(0, 1.02, text, transform=ax.transAxes, fontsize=10,
            color=TEXT_SECONDARY, va="bottom", ha="left")


def save(fig: plt.Figure, name: str) -> Path:
    FIG_DIR.mkdir(parents=True, exist_ok=True)
    path = FIG_DIR / f"{name}.png"
    fig.savefig(path, bbox_inches="tight")
    return path
