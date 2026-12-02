"""Silhouette lineup: every weapon's first-person Gun (with its child parts at rest, plus its default library optic
where the gun has an OpticRail) as an orthographic right-side profile at one shared scale, in flat black and painted,
one sheet per class, plus a pairwise look-alike score within each class. Vehicles (every export_vehicle.py rig under
art/) form their own class, drawn whole at px / 10 pixels per stud and aligned on their Ground point.

    python tools/build_lineup.py [--px 240] [--add Name:Class ...]

--add puts a weapon on the roster before it has a def (its art/<name>/export must exist), e.g. --add Lapwing:Gadget.

Read-only on the weapons: it reads what the game shows, the exports (art/<weapon>/export/rig.json, mesh_<Part>.txt and
atlas.rgba / palette.rgba) and the optics library's (art/optics/<id>/export/), never a .blend. Writes art/lineup/:
  <class>.png          one row per weapon: name, default optic and size; the flat black silhouette; the painted profile
                       (texture colour, light from above-front, backfaces culled as on Roblox). Rows line up on the
                       grip (the right fist) and the bore (Muzzle height). 1-stud scale bar at the top.
  lookalikes.png       the ranked in-class pairs, each as an overlay of the two aligned silhouettes
                       (first gun only = red, second only = blue, shared = dark).
  lineup.json          per weapon: size, anchors, dominant colours; per in-class pair: silhouette IoU (aligned on
                       grip and bore, and the best within a small shift), the colour distance and the verdict.

Similarity: silhouette IoU at the shared scale (size counts: a long and a short gun of the same outline are not twins),
"best" being the highest IoU within SHIFT studs of the grip/bore alignment. Colour: the visible surface's dominant
colours (k-means in CIELAB, pixel-weighted) compared both ways, mean nearest delta-E. A pair is flagged when its
silhouettes are too close (best IoU >= FLAG_IOU), or close-ish and the same colours (best IoU >= NEAR_IOU and
delta-E <= SAME_COLOUR)."""
import json
import math
import os
import re
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, ".."))
OUT = os.path.join(REPO, "art", "lineup")
CLASSES = ["Pistol", "SMG", "Rifle", "DMR", "Sniper", "LMG", "Shotgun", "Launcher", "Melee", "Gadget", "Vehicle"]
SHEET_NAME = {"Pistol": "pistols", "SMG": "smgs", "Rifle": "rifles", "DMR": "dmrs", "Sniper": "snipers", "LMG": "lmgs",
              "Shotgun": "shotguns", "Launcher": "launchers", "Melee": "melee", "Gadget": "gadgets",
              "Vehicle": "vehicles"}
VEHICLE_PX_DIV = 10  # vehicles are 16-31 studs long: their class renders at px / 10 pixels per stud
HIDDEN_WITH_OPTIC = ("RearSight", "FrontSight")  # docs/optics.md
SKIP_PARTS = ("Lens",)  # glass (transparent in game)
PARK_MARGIN = 0.03  # studs: a part whose bounds miss the Gun part's by more than this is parked out of view
SS = 3  # supersampling for the painted profile
SHIFT = 0.12  # studs: the best-IoU search window around the grip/bore alignment
FLAG_IOU = 0.72
NEAR_IOU = 0.60
SAME_COLOUR = 12.0
LIGHT = np.array([0.35, 0.80, -0.45])
LIGHT = LIGHT / np.linalg.norm(LIGHT)
BG = (236, 236, 232)
FONT = "C:/Windows/Fonts/arial.ttf"
FONT_B = "C:/Windows/Fonts/arialbd.ttf"


def font(size, bold=False):
    try:
        return ImageFont.truetype(FONT_B if bold else FONT, size)
    except OSError:
        return ImageFont.load_default()


def cf_mat(cf):
    m = np.eye(4)
    m[:3, 3] = cf[0:3]
    m[0, :3], m[1, :3], m[2, :3] = cf[3:6], cf[6:9], cf[9:12]
    return m


def load_mesh(path):
    with open(path) as fh:
        nv, nt = (int(x) for x in fh.readline().split())
        data = np.loadtxt(fh, max_rows=nv, dtype=float).reshape(-1, 8)
        fh.seek(0)
        lines = fh.read().split("\n")
    tris = np.array([[int(x) for x in ln.split()] for ln in lines[1 + nv:1 + nv + nt]], dtype=int).reshape(-1, 3)
    return data[:, 0:3], data[:, 3:6], data[:, 6:8], tris


def load_texture(export_dir, rig):
    tex = rig.get("texture")
    if tex and os.path.exists(os.path.join(export_dir, tex["file"])):
        s = tex["size"]
        raw = np.fromfile(os.path.join(export_dir, tex["file"]), dtype=np.uint8)
    else:
        s = rig.get("palette", {}).get("size", 256)
        raw = np.fromfile(os.path.join(export_dir, "palette.rgba"), dtype=np.uint8)
    return raw.reshape(s, s, 4)[:, :, :3].astype(float) / 255.0


def roster():
    out = []
    wdir = os.path.join(REPO, "src", "shared", "Combat", "Weapons")
    for f in sorted(os.listdir(wdir)):
        if not f.endswith(".lua") or f == "init.lua":
            continue
        s = open(os.path.join(wdir, f), encoding="utf-8").read()
        cls = re.search(r'\bClass\s*=\s*"(\w+)"', s)
        opt = re.search(r'\bOptic\s*=\s*"(\w+)"', s)
        name = f[:-4]
        if cls and os.path.exists(os.path.join(REPO, "art", name.lower(), "export", "rig.json")):
            out.append((name, cls.group(1), opt.group(1) if opt else None))
    have = {n for n, _c, _o in out}
    for i, a in enumerate(sys.argv):  # --add Name:Class for a weapon whose def isn't written yet
        if a == "--add" and i + 1 < len(sys.argv):
            name, cls = sys.argv[i + 1].split(":")
            if name not in have and os.path.exists(os.path.join(REPO, "art", name.lower(), "export", "rig.json")):
                out.append((name, cls, None))
    return out


def vehicle_roster():
    """Every vehicle export (tools/blender/export_vehicle.py: rig.json with an id, a display name and keyed parts)."""
    out = []
    art = os.path.join(REPO, "art")
    for d in sorted(os.listdir(art)):
        path = os.path.join(art, d, "export", "rig.json")
        if not os.path.exists(path):
            continue
        try:
            rig = json.load(open(path))
        except ValueError:
            continue
        if (isinstance(rig, dict) and rig.get("id") and rig.get("display") and rig.get("parts")
                and all("key" in p for p in rig["parts"])):
            out.append((rig["name"], "Vehicle", None))
    return out


class Gun:
    """One weapon's Gun subtree at rest (plus its seated optic), in gun space: x right (toward the camera), y up,
    -z forward (the muzzle). Triangles carry their colour texture and gun-space normal."""

    def __init__(self, name, cls, optic):
        self.name, self.cls = name, cls
        ex = os.path.join(REPO, "art", name.lower(), "export")
        rig = json.load(open(os.path.join(ex, "rig.json")))
        parts = {p["name"]: p for p in rig["parts"]}
        att = {a["name"]: a for a in rig["attachments"]}
        g_inv = np.linalg.inv(cf_mat(parts["Gun"]["root"]))

        def under_gun(n):
            while n:
                if n == "Gun":
                    return True
                n = parts[n]["parent"]
            return False

        rail = att.get("OpticRail")
        self.railed = rail is not None
        self.optic = optic if optic and optic != "Irons" and rail else None
        tex = load_texture(ex, rig)
        self.batches = []  # (gun-space verts (M,3,3), normals (M,3), uvs (M,3,2), texture)
        # reload props parked out of view at rest (e.g. BUZZARD's speedloader) are not drawn: a part is kept when its
        # bounds touch a kept part's (starting from the Gun), so a slide's sight or a hanging belt stays
        cand, box = {}, {}
        signs = np.array([[sx, sy, sz] for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)])
        for p in rig["parts"]:
            n = p["name"]
            if not p["mesh"] or not under_gun(n) or n in SKIP_PARTS or p.get("tint"):
                continue
            if self.optic and n in HIDDEN_WITH_OPTIC:
                continue
            m = g_inv @ cf_mat(p["root"])
            corners = signs * np.array(p["size"]) / 2 @ m[:3, :3].T + m[:3, 3]
            cand[n], box[n] = m, (corners.min(0) - PARK_MARGIN / 2, corners.max(0) + PARK_MARGIN / 2)
        kept, grown = {"Gun"}, True
        while grown:
            grown = False
            for n in cand:
                if n not in kept and any(np.all(box[n][0] <= box[k][1]) and np.all(box[k][0] <= box[n][1])
                                         for k in kept):
                    kept.add(n)
                    grown = True
        self.parked = [n for n in cand if n not in kept]
        for n, m in cand.items():
            if n in kept:
                self.add(os.path.join(ex, "mesh_%s.txt" % n), m, tex)
        if self.optic:
            ox = os.path.join(REPO, "art", "optics", self.optic.lower(), "export")
            orig = json.load(open(os.path.join(ox, "rig.json")))
            mount = next(a for a in orig["attachments"] if a["name"] == "Mount")
            carrier = cf_mat(parts[rail["part"]]["root"])
            body = carrier @ cf_mat(rail["cframe"]) @ np.linalg.inv(cf_mat(mount["cframe"]))  # optics-importer
            self.add(os.path.join(ox, "mesh_Body.txt"), g_inv @ body, load_texture(ox, orig))
        # anchors, gun space: the grip = the right fist (the RightForearm block's end nearest the Gun);
        # the bore = Muzzle (guns), else the grip's height (melee, gadgets)
        fa = parts.get("RightForearm")
        fm = g_inv @ cf_mat(fa["root"])
        axis = int(np.argmax(fa["size"]))
        ends = [fm[:3, 3] + s * fm[:3, axis] * fa["size"][axis] / 2 for s in (1, -1)]
        self.grip = min(ends, key=lambda e: np.linalg.norm(e))
        mz = att.get("Muzzle") if cls not in ("Melee", "Gadget") else None
        if mz:
            self.bore = (g_inv @ cf_mat(parts[mz["part"]]["root"]) @ cf_mat(mz["cframe"]))[:3, 3]
        else:
            self.bore = self.grip

    def add(self, mesh_path, m, tex):
        v, nrm, uv, tris = load_mesh(mesh_path)
        vw = v @ m[:3, :3].T + m[:3, 3]
        nw = nrm @ m[:3, :3].T
        self.batches.append((vw[tris], nw[tris[:, 0]], uv[tris], tex))

    def bounds(self):
        allv = np.concatenate([b[0].reshape(-1, 3) for b in self.batches])
        h, v = -allv[:, 2], allv[:, 1]
        return h.min(), h.max(), v.min(), v.max()

    def render(self, px):
        """Side profile at px pixels per stud: (painted RGBA, flat-colour RGB, silhouette mask) at px, and the
        anchors in pixels (grip x, bore y)."""
        h0, h1, v0, v1 = self.bounds()
        pad = 2.0 / px
        h0, h1, v0, v1 = h0 - pad, h1 + pad, v0 - pad, v1 + pad
        k = px * SS
        W, H = int(math.ceil((h1 - h0) * k)), int(math.ceil((v1 - v0) * k))
        col = np.zeros((H, W, 3))
        flat = np.zeros((H, W, 3))
        depth = np.full((H, W), -1e9)
        mask = np.zeros((H, W), dtype=bool)
        for verts, normals, uvs, tex in self.batches:
            ts = tex.shape[0]
            X = (-verts[:, :, 2] - h0) * k
            Y = (v1 - verts[:, :, 1]) * k
            D = verts[:, :, 0]
            facing = normals[:, 0] > 1e-4
            shade = 0.62 + 0.38 * np.clip(normals @ LIGHT, 0, 1)
            for i in range(len(verts)):
                x, y = X[i], Y[i]
                area = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0])
                if abs(area) < 1e-9:
                    continue
                xa, xb = max(int(math.floor(x.min())), 0), min(int(math.ceil(x.max())), W - 1)
                ya, yb = max(int(math.floor(y.min())), 0), min(int(math.ceil(y.max())), H - 1)
                if xb < xa or yb < ya:
                    continue
                gx, gy = np.meshgrid(np.arange(xa, xb + 1) + 0.5, np.arange(ya, yb + 1) + 0.5)
                w0 = ((x[1] - gx) * (y[2] - gy) - (x[2] - gx) * (y[1] - gy)) / area
                w1 = ((x[2] - gx) * (y[0] - gy) - (x[0] - gx) * (y[2] - gy)) / area
                w2 = 1.0 - w0 - w1
                inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
                if not inside.any():
                    continue
                mask[ya:yb + 1, xa:xb + 1] |= inside
                if not facing[i]:
                    continue
                d = w0 * D[i, 0] + w1 * D[i, 1] + w2 * D[i, 2]
                sub = depth[ya:yb + 1, xa:xb + 1]
                win = inside & (d > sub)
                if not win.any():
                    continue
                u = w0 * uvs[i, 0, 0] + w1 * uvs[i, 1, 0] + w2 * uvs[i, 2, 0]
                vv = w0 * uvs[i, 0, 1] + w1 * uvs[i, 1, 1] + w2 * uvs[i, 2, 1]
                tx = np.clip((u[win] * ts).astype(int), 0, ts - 1)
                ty = np.clip((vv[win] * ts).astype(int), 0, ts - 1)
                c = tex[ty, tx]
                sub[win] = d[win]
                fl = flat[ya:yb + 1, xa:xb + 1]
                fl[win] = c
                cc = col[ya:yb + 1, xa:xb + 1]
                cc[win] = c * shade[i]
        # back faces only (e.g. looking into an open shell): fill any covered pixel no front face reached
        hole = mask & (depth < -1e8)
        col[hole] = 0.12
        flat[hole] = 0.12

        def down(a):
            h, w = a.shape[0] // SS * SS, a.shape[1] // SS * SS
            a = a[:h, :w]
            return a.reshape(h // SS, SS, w // SS, SS, *a.shape[2:]).mean(axis=(1, 3))

        cov = down(mask.astype(float))
        painted = np.zeros(cov.shape + (4,))
        cmean = down(col * mask[..., None])
        painted[..., :3] = np.where(cov[..., None] > 0, cmean / np.maximum(cov[..., None], 1e-6), 0)
        painted[..., 3] = cov
        flat_d = down(flat * mask[..., None]) / np.maximum(cov[..., None], 1e-6)
        anchor = ((self.grip[2] * -1 - h0) * px, (v1 - self.bore[1]) * px)
        size = (self.bounds()[1] - self.bounds()[0], self.bounds()[3] - self.bounds()[2])
        return painted, flat_d, cov >= 0.5, anchor, size


def srgb_to_lab(rgb):
    c = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    m = np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]])
    xyz = c @ m.T / np.array([0.95047, 1.0, 1.08883])
    f = np.where(xyz > 0.008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
    return np.stack([116 * f[:, 1] - 16, 500 * (f[:, 0] - f[:, 1]), 200 * (f[:, 1] - f[:, 2])], axis=1)


def dominant(flat, mask, k=4):
    px = flat[mask]
    lab = srgb_to_lab(np.clip(px, 0, 1))
    # deterministic farthest-point init, then k-means
    cent = [lab[np.argmin(lab[:, 0])]]
    for _ in range(k - 1):
        d = np.min([np.linalg.norm(lab - c, axis=1) for c in cent], axis=0)
        cent.append(lab[np.argmax(d)])
    cent = np.array(cent)
    for _ in range(25):
        lbl = np.argmin(((lab[:, None, :] - cent[None]) ** 2).sum(-1), axis=1)
        cent = np.array([lab[lbl == j].mean(0) if (lbl == j).any() else cent[j] for j in range(k)])
    w = np.bincount(lbl, minlength=k) / len(lbl)
    rgb = np.array([px[lbl == j].mean(0) if (lbl == j).any() else [0, 0, 0] for j in range(k)])
    order = np.argsort(-w)
    return cent[order], w[order], rgb[order]


def colour_distance(a, b):
    (ca, wa, _), (cb, wb, _) = a, b
    d = np.linalg.norm(ca[:, None] - cb[None], axis=2)
    return float(0.5 * ((wa * d.min(1)).sum() + (wb * d.min(0)).sum()))


class Vehicle(Gun):
    """A vehicle at rest (every part), in vehicle space (x right, y up, -z forward: the same axes as gun space), its
    anchors on the Ground attachment (the footprint's centre on the ground), so pairs align on where they stand."""

    def __init__(self, name, cls, optic=None):
        self.name, self.cls, self.optic, self.railed, self.parked = name, cls, None, False, []
        ex = os.path.join(REPO, "art", name.lower(), "export")
        rig = json.load(open(os.path.join(ex, "rig.json")))
        tex = load_texture(ex, rig)
        self.batches = []
        for p in rig["parts"]:
            self.add(os.path.join(ex, p["file"]), cf_mat(p["cframe"]), tex)
        chassis = next(p for p in rig["parts"] if p.get("parent") is None)
        ground = next((a for a in rig["attachments"] if a["name"] == "Ground"), None)
        g = (cf_mat(chassis["cframe"]) @ cf_mat(ground["cframe"]))[:3, 3] if ground else np.zeros(3)
        self.grip = self.bore = g


def iou_pair(ma, aa, mb, ab, px):
    """IoU with the anchors coinciding, and the best IoU within SHIFT studs of it (FFT cross-correlation)."""
    r = int(round(SHIFT * px))
    # canvas: both masks placed with their anchors at the same point, plus r of slack each side
    ax, ay = int(round(aa[0])), int(round(aa[1]))
    bx, by = int(round(ab[0])), int(round(ab[1]))
    left = max(ax, bx) + r
    top = max(ay, by) + r
    W = left + max(ma.shape[1] - ax, mb.shape[1] - bx) + r
    H = top + max(ma.shape[0] - ay, mb.shape[0] - by) + r
    A = np.zeros((H, W))
    B = np.zeros((H, W))
    A[top - ay:top - ay + ma.shape[0], left - ax:left - ax + ma.shape[1]] = ma
    B[top - by:top - by + mb.shape[0], left - bx:left - bx + mb.shape[1]] = mb
    inter0 = float((A * B).sum())
    sa, sb = A.sum(), B.sum()
    aligned = inter0 / (sa + sb - inter0)
    fa, fb = np.fft.rfft2(A), np.fft.rfft2(B)
    corr = np.fft.irfft2(fa * np.conj(fb), s=A.shape)  # corr[dy, dx] = sum A(p) B(p - d)
    best, at = aligned, (0, 0)
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            inter = corr[dy % H, dx % W]
            iou = inter / (sa + sb - inter)
            if iou > best + 1e-9:
                best, at = iou, (dx, dy)
    return aligned, float(best), (at[0] / px, at[1] / px), (A, B, top, left)


def overlay_img(A, B, dx, dy):
    B = np.roll(np.roll(B, dy, axis=0), dx, axis=1)
    img = np.full(A.shape + (3,), 255, dtype=np.uint8)
    a, b = A > 0, B > 0
    img[a & ~b] = (220, 60, 50)
    img[b & ~a] = (50, 90, 220)
    img[a & b] = (40, 40, 46)
    ys, xs = np.nonzero(a | b)
    return Image.fromarray(img[max(ys.min() - 6, 0):ys.max() + 7, max(xs.min() - 6, 0):xs.max() + 7])


def main():
    px = int(sys.argv[sys.argv.index("--px") + 1]) if "--px" in sys.argv else 240
    os.makedirs(OUT, exist_ok=True)
    guns = {}
    vpx = max(4, px // VEHICLE_PX_DIV)
    for name, cls, optic in roster() + vehicle_roster():
        g = Vehicle(name, cls) if cls == "Vehicle" else Gun(name, cls, optic)
        gpx = vpx if cls == "Vehicle" else px
        painted, flat, mask, anchor, size = g.render(gpx)
        dom = dominant(flat, mask)
        guns[name] = dict(gun=g, painted=painted, mask=mask, anchor=anchor, size=size, dom=dom, px=gpx)
        print("rendered", name, cls, g.optic, "%.2f x %.2f studs" % size, "parked:", g.parked)

    report = {"px_per_stud": px, "rules": {"shift_studs": SHIFT, "flag_iou": FLAG_IOU, "near_iou": NEAR_IOU,
                                           "same_colour_dE": SAME_COLOUR}, "weapons": {}, "pairs": []}
    overlays = []
    for cls in CLASSES:
        names = [n for n, d in guns.items() if d["gun"].cls == cls]
        cpx = vpx if cls == "Vehicle" else px
        for n in names:
            d = guns[n]
            report["weapons"][n] = {
                "class": cls, "optic": d["gun"].optic, "parked": d["gun"].parked, "length": round(d["size"][0], 3),
                "height": round(d["size"][1], 3),
                "dominant": [{"rgb": [int(round(c * 255)) for c in rgb], "share": round(float(w), 3)}
                             for rgb, w in zip(d["dom"][2], d["dom"][1])]}
        for i, a in enumerate(names):
            for b in names[i + 1:]:
                A, B = guns[a], guns[b]
                aligned, best, shift, (ca, cb, _t, _l) = iou_pair(A["mask"], A["anchor"], B["mask"], B["anchor"], cpx)
                de = colour_distance(A["dom"], B["dom"])
                flag = best >= FLAG_IOU or (best >= NEAR_IOU and de <= SAME_COLOUR)
                score = best * (1.0 - 0.35 * min(de / 40.0, 1.0))
                report["pairs"].append({"class": cls, "a": a, "b": b, "iou_aligned": round(aligned, 3),
                                        "iou_best": round(best, 3), "best_shift": [round(s, 3) for s in shift],
                                        "colour_dE": round(de, 1), "score": round(score, 3), "flag": flag})
                overlays.append((score, a, b, aligned, best, de, flag,
                                 overlay_img(ca, cb, int(round(shift[0] * cpx)), int(round(shift[1] * cpx)))))
        if names:
            sheet(cls, [(n, guns[n]) for n in names], cpx)
    report["pairs"].sort(key=lambda p: -p["score"])
    json.dump(report, open(os.path.join(OUT, "lineup.json"), "w", newline="\n"), indent=1)
    lookalikes(sorted(overlays, key=lambda o: -o[0]), px)
    for p in report["pairs"]:
        print("%-8s %-9s %-9s IoU %.2f (best %.2f) dE %5.1f score %.3f %s" % (
            p["class"], p["a"], p["b"], p["iou_aligned"], p["iou_best"], p["colour_dE"], p["score"],
            "FLAG" if p["flag"] else ""))


def sheet(cls, rows, px):
    """One row per weapon: label | silhouette | painted, both lined up on the grip and bore."""
    lab_w = 260
    left = max(d["anchor"][0] for _, d in rows)
    right = max(d["mask"].shape[1] - d["anchor"][0] for _, d in rows)
    col_w = int(left + right) + 40
    gap = 24
    heights = []
    for _, d in rows:
        up = d["anchor"][1]
        dn = d["mask"].shape[0] - d["anchor"][1]
        heights.append((up, dn))
    top_h = 120
    min_h = 84  # the label block
    row_h = [int(max(u + dn, min_h)) + gap for u, dn in heights]
    W = max(lab_w + 2 * col_w + 40, 1100)  # room for the title and the scale bar on the small classes
    H = top_h + sum(row_h) + 20
    img = Image.new("RGB", (W, H), BG)
    dr = ImageDraw.Draw(img)
    dr.text((20, 16), "%s: side profiles at one scale (%d px per stud)" % (SHEET_NAME[cls].upper(), px),
            fill=(20, 20, 20), font=font(26, True))
    dr.text((20, 52), "rows line up on where each stands (its Ground point), whole vehicles" if cls == "Vehicle" else
            "rows line up on the grip (right fist) and the bore; default optic seated where railed",
            fill=(80, 80, 80), font=font(16))
    for i, title in enumerate(("silhouette", "painted")):
        x0 = lab_w + i * (col_w + 20)
        dr.text((x0 + 20, top_h - 30), title, fill=(60, 60, 60), font=font(18, True))
    # 1-stud scale bar
    sx = W - 40 - px
    dr.rectangle((sx, 60, sx + px, 66), fill=(20, 20, 20))
    dr.text((sx, 34), "1 stud", fill=(20, 20, 20), font=font(16))
    y = top_h
    for (name, d), rh, (u, dn) in zip(rows, row_h, heights):
        g = d["gun"]
        cy = y + int(u) + max(0, int(min_h - (u + dn)) // 2)  # the bore line; short guns centred on the label
        dr.line((20, y + rh - gap // 2, W - 20, y + rh - gap // 2), fill=(210, 210, 205))
        dr.text((20, y + 8), name.upper(), fill=(20, 20, 20), font=font(22, True))
        sight = g.optic or ("irons (railed)" if g.railed else "irons / baked sight")
        lines = ([] if cls in ("Melee", "Gadget", "Vehicle") else ["sight: %s" % sight]) + ["%.2f x %.2f studs" % d["size"]]
        for j, t in enumerate(lines):
            dr.text((20, y + 38 + 20 * j), t, fill=(70, 70, 70), font=font(15))
        ax, ay = d["anchor"]
        ox = int(round(left - ax))
        oy = int(round(cy - ay))
        m = d["mask"]
        sil = Image.fromarray(np.where(m, 0, 255).astype(np.uint8))
        alpha = Image.fromarray((m * 255).astype(np.uint8))
        img.paste(sil.convert("RGB"), (lab_w + 20 + ox, oy), alpha)
        p = d["painted"]
        rgba = Image.fromarray(np.clip(p * 255, 0, 255).astype(np.uint8), "RGBA")
        img.paste(rgba, (lab_w + col_w + 40 + ox, oy), rgba)
        y += rh
    img.save(os.path.join(OUT, "%s.png" % SHEET_NAME[cls]))


def lookalikes(ranked, px, n=12):
    cells = ranked[:n]
    wmax = max(o[7].width for o in cells)
    pad = 16
    lab_h = 54
    H = 80 + sum(o[7].height + lab_h + pad for o in cells)
    img = Image.new("RGB", (wmax + 2 * pad + 380, H), BG)
    dr = ImageDraw.Draw(img)
    dr.text((pad, 16), "Look-alike pairs, ranked (same class, same scale)", fill=(20, 20, 20), font=font(26, True))
    dr.text((pad, 50), "red = first only, blue = second only, dark = shared; aligned on grip and bore, best shift",
            fill=(80, 80, 80), font=font(16))
    y = 80
    for score, a, b, aligned, best, de, flag, ov in cells:
        dr.text((pad, y), "%s vs %s" % (a.upper(), b.upper()), fill=(200, 30, 30) if flag else (20, 20, 20),
                font=font(20, True))
        dr.text((pad, y + 26), "silhouette IoU %.2f (best %.2f)   colour dE %.1f   %s" % (
            aligned, best, de, "FLAGGED" if flag else ""), fill=(70, 70, 70), font=font(15))
        img.paste(ov, (pad, y + lab_h))
        y += ov.height + lab_h + pad
    img.save(os.path.join(OUT, "lookalikes.png"))


if __name__ == "__main__":
    main()
