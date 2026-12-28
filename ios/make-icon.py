"""Turn assets/lueur_logo_v1.1 into the app icons.

The logo is drawn as a rounded tile on a pale background, but iOS wants a full
square and rounds it itself. Crop to the tile and extend its edge colors into
the corners. Needs Pillow, numpy and scipy.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

here = Path(__file__).parent
logo = Image.open(here.parent / "assets/lueur_logo_v1.1").convert("RGB")
# The tile is everything the pale background doesn't reach from the corner. Go in
# a little further, past its blurred rim.
pale, _ = ndimage.label(np.asarray(logo).min(axis=2) > 150)
inside = ndimage.binary_erosion(pale != pale[0, 0], iterations=5)
rows, columns = np.where(inside.any(axis=1))[0], np.where(inside.any(axis=0))[0]
box = np.s_[rows[0]:rows[-1] + 1, columns[0]:columns[-1] + 1]
tile, keep = np.asarray(logo).astype(float)[box], inside[box]

nearest = ndimage.distance_transform_edt(~keep, return_distances=False, return_indices=True)
filled = tile[nearest[0], nearest[1]]
soft = np.stack([ndimage.gaussian_filter(filled[..., c], 12) for c in range(3)], -1)
blend = np.clip(ndimage.distance_transform_edt(~keep) / 10, 0, 1)[..., None]
icon = Image.fromarray((filled * (1 - blend) + soft * blend).round().astype("uint8"))
icon = icon.resize((1024, 1024), Image.LANCZOS)
icon.save(here / "Sources/Assets.xcassets/AppIcon.appiconset/icon.png")

# Mac icons carry their own rounded shape and margin.
big = Image.new("L", (3296, 3296))
ImageDraw.Draw(big).rounded_rectangle((0, 0, 3295, 3295), 740, fill=255)
mac = Image.new("RGBA", (1024, 1024))
mac.paste(icon.resize((824, 824), Image.LANCZOS), (100, 100), big.resize((824, 824), Image.LANCZOS))
for size in (16, 32, 64, 128, 256, 512, 1024):
    mac.resize((size, size), Image.LANCZOS).save(here / f"Mac/Assets.xcassets/AppIcon.appiconset/{size}.png")
