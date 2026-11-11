#!/usr/bin/env python3
"""Combines a traced drawing (vectorize-line-art.swift output) with its labels into the art file Glide loads.

  python3 scripts/mouse-art/build-art.py traced.json productivity.labels.json App/Resources/MouseArt/productivity.json
"""
import json, math, sys

traced = json.load(open(sys.argv[1]))
labels = json.load(open(sys.argv[2]))
def pts_of(path):
    t = path.split()
    return [(float(t[i][1:]), float(t[i + 1])) for i in range(len(t) - 1) if t[i][0] in "ML"]

def bbox(pts):
    xs = [x for x, _ in pts]; ys = [y for _, y in pts]
    return min(xs), min(ys), max(xs), max(ys)

def hull(pts):
    pts = sorted(set(pts))
    if len(pts) < 3:
        return pts
    def cross(o, a, b): return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0: lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0: upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]

# Automatic wheels: everything traced inside the box gives the wheel's axis (principal direction) and size.
auto_wheels = {}
drop = set(labels.get("dropRegions", []))
for control, spec in labels.get("autoWheel", {}).items():
    x0, y0, x1, y1 = spec["box"]
    inside = lambda p: x0 <= p[0] <= x1 and y0 <= p[1] <= y1
    pts = []
    for r in traced["regions"]:
        rp = pts_of(r["path"]); bx = bbox(rp)
        if bx[0] >= x0 and bx[1] >= y0 and bx[2] <= x1 and bx[3] <= y1:
            pts += rp
            if r["area"] < spec.get("dropBelow", 1000):
                drop.add(r["id"])
    for st in traced["strokes"]:
        pts += [p for p in pts_of(st) if inside(p)]
    mx = sum(x for x, _ in pts) / len(pts); my = sum(y for _, y in pts) / len(pts)
    sxx = sum((x - mx) ** 2 for x, _ in pts); syy = sum((y - my) ** 2 for _, y in pts); sxy = sum((x - mx) * (y - my) for x, y in pts)
    a = 0.5 * math.atan2(2 * sxy, sxx - syy); ux, uy = math.cos(a), math.sin(a); vx, vy = -uy, ux
    al = [(x - mx) * ux + (y - my) * uy for x, y in pts]; ac = [(x - mx) * vx + (y - my) * vy for x, y in pts]
    cl, cc = (max(al) + min(al)) / 2, (max(ac) + min(ac)) / 2
    cx, cy = mx + ux * cl + vx * cc, my + uy * cl + vy * cc
    length, width = (max(al) - min(al)) * spec.get("lengthScale", 0.78), (max(ac) - min(ac)) * spec.get("widthScale", 0.56)
    # Optional nudges: 'angleOffset' turns the wheel (degrees, positive clockwise), 'shift' moves it [dx, dy].
    cx, cy = cx + spec.get("shift", [0, 0])[0], cy + spec.get("shift", [0, 0])[1]
    auto_wheels[control] = (cx, cy, length, width, math.degrees(a) + spec.get("angleOffset", 0), spec.get("ridges", 10), (max(al) - min(al)), (max(ac) - min(ac)))
    labels.setdefault("clearStrokesIn", []).append([x0, y0, x1, y1])

# Designed four-sided buttons: a traced key (any rounded quadrilateral seen in perspective) is replaced by
# a clean quad fitted to its outline, with straight sides and evenly rounded corners.
def line_fit(ps):
    mx = sum(x for x, _ in ps) / len(ps); my = sum(y for _, y in ps) / len(ps)
    sxx = sum((x - mx) ** 2 for x, _ in ps); syy = sum((y - my) ** 2 for _, y in ps); sxy = sum((x - mx) * (y - my) for x, y in ps)
    a = 0.5 * math.atan2(2 * sxy, sxx - syy)
    return (mx, my), (math.cos(a), math.sin(a))

def intersect(l1, l2):
    (px, py), (dx, dy) = l1; (qx, qy), (ex, ey) = l2
    den = dx * ey - dy * ex
    if abs(den) < 1e-9:
        return ((px + qx) / 2, (py + qy) / 2)
    t = ((qx - px) * ey - (qy - py) * ex) / den
    return (px + dx * t, py + dy * t)

def seg_dist(p, a, b):
    vx, vy = b[0] - a[0], b[1] - a[1]; L2 = vx * vx + vy * vy or 1
    t = max(0, min(1, ((p[0] - a[0]) * vx + (p[1] - a[1]) * vy) / L2))
    return math.hypot(p[0] - a[0] - vx * t, p[1] - a[1] - vy * t)

def axes_extent(ps, a1, a2):
    """Ranges of the points along two directions (as a skewed coordinate system), and the parallelogram's area."""
    d1, d2 = (math.cos(a1), math.sin(a1)), (math.cos(a2), math.sin(a2))
    det = d1[0] * d2[1] - d1[1] * d2[0]
    if abs(det) < 0.2:
        return None
    us = [(x * d2[1] - y * d2[0]) / det for x, y in ps]; vs = [(d1[0] * y - d1[1] * x) / det for x, y in ps]
    return min(us), max(us), min(vs), max(vs), (max(us) - min(us)) * (max(vs) - min(vs)) * abs(det)

def best_axes(keys):
    """The two side directions that wrap the keys most tightly (smallest total parallelogram area)."""
    best = None
    for i in range(0, 180, 2):
        for j in range(i + 30, i + 151, 2):
            a1, a2 = math.radians(i), math.radians(j)
            total = 0
            for ps in keys:
                e = axes_extent(ps, a1, a2)
                if e is None: total = None; break
                total += e[4]
            if total is not None and (best is None or total < best[0]):
                best = (total, a1, a2)
    return best[1], best[2]

def fit_quad(ps, inset, axes):
    a1, a2 = axes
    u0, u1, v0, v1, _ = axes_extent(ps, a1, a2)
    d1, d2 = (math.cos(a1), math.sin(a1)), (math.cos(a2), math.sin(a2))
    # Inset each pair of sides by the same distance, measured square to the side.
    sin = abs(d1[0] * d2[1] - d1[1] * d2[0])
    du, dv = inset / sin, inset / sin
    u0, u1, v0, v1 = u0 + du, u1 - du, v0 + dv, v1 - dv
    return [(u * d1[0] + v * d2[0], u * d1[1] + v * d2[1]) for u, v in ((u0, v0), (u1, v0), (u1, v1), (u0, v1))]

def rounded(poly, r, steps=5):
    out = []
    n = len(poly)
    for i in range(n):
        p, a, b = poly[i], poly[i - 1], poly[(i + 1) % n]
        da, db = math.hypot(a[0] - p[0], a[1] - p[1]), math.hypot(b[0] - p[0], b[1] - p[1])
        rr = min(r, da * 0.45, db * 0.45)
        p1 = (p[0] + (a[0] - p[0]) / da * rr, p[1] + (a[1] - p[1]) / da * rr)
        p2 = (p[0] + (b[0] - p[0]) / db * rr, p[1] + (b[1] - p[1]) / db * rr)
        for k in range(steps + 1):
            t = k / steps
            out.append(((1 - t) ** 2 * p1[0] + 2 * (1 - t) * t * p[0] + t * t * p2[0], (1 - t) ** 2 * p1[1] + 2 * (1 - t) * t * p[1] + t * t * p2[1]))
        q = (p[0] + (b[0] - p[0]) / db * (db - rr), p[1] + (b[1] - p[1]) / db * (db - rr))
        for k in (1, 2):   # points along the straight side keep the app's smoothing from bowing it
            out.append((p2[0] + (q[0] - p2[0]) * k / 3, p2[1] + (q[1] - p2[1]) * k / 3))
    return out

quad_paths, quad_cutouts = {}, []
region_by_id = {r["id"]: r for r in traced["regions"]}
quad_points = {c: pts_of(region_by_id[rid]["path"]) for c, rid in labels.get("quads", {}).items()}
shared_axes = best_axes(list(quad_points.values())) if quad_points and labels.get("quadSharedAxes") else None
for control, rid in labels.get("quads", {}).items():
    ps = quad_points[control]
    axes = shared_axes or best_axes([ps])
    quad = fit_quad(ps, labels.get("quadInset", 3), axes)
    corner = labels.get("quadCorners", {}).get(control, labels.get("quadCorner", 9))
    quad_paths[control] = "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in rounded(quad, corner)) + " Z"
    outer = fit_quad(ps, -labels.get("quadClear", 5), axes)   # traced lines this close around the button are hidden
    quad_cutouts.append("M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in rounded(outer, corner + 4)) + " Z")
    drop.add(rid)
    labels["regions"].pop(control, None)
traced["regions"] = [r for r in traced["regions"] if r["id"] not in drop]
by_id = {r["id"]: r["path"] for r in traced["regions"]}
hotspots = []
for control, ids in labels["regions"].items():
    if not ids:
        continue   # drawn as a designed shape below
    paths = [by_id[i] for i in ids if i in by_id]
    missing = [i for i in ids if i not in by_id]
    if missing:
        sys.exit(f"{control}: regions {missing} not in the traced file")
    hotspots.append({"id": control, "path": " ".join(paths)})
def points(path):
    t = path.split()
    return [(float(t[i][1:]), float(t[i + 1])) for i in range(len(t) - 1) if t[i][0] in "ML"]

def grow(poly, by):
    cx = sum(p[0] for p in poly) / len(poly); cy = sum(p[1] for p in poly) / len(poly)
    out = []
    for x, y in poly:
        dx, dy = x - cx, y - cy; d = max((dx * dx + dy * dy) ** 0.5, 1)
        out.append((x + dx / d * by, y + dy / d * by))
    return out

extra_paths = dict(labels.get("extra", {}))
extra_paths.update(quad_paths)

def capsule(cx, cy, length, width, angle, steps=10):
    """A clean pill shape along an axis, as a polygon."""
    a = math.radians(angle); ux, uy = math.cos(a), math.sin(a); vx, vy = -uy, ux
    r = width / 2; half = length / 2 - r
    pts = []
    for end, sign in ((half, 1), (-half, -1)):
        ex, ey = cx + ux * end, cy + uy * end
        for i in range(steps + 1):
            t = math.pi * i / steps
            dx = sign * (ux * math.sin(t)) + sign * (vx * math.cos(t)) * -1
            dy = sign * (uy * math.sin(t)) + sign * (vy * math.cos(t)) * -1
            pts.append((ex + dx * r, ey + dy * r))
    return pts

for control, (cx, cy, length, width, angle) in labels.get("capsules", {}).items():
    poly = capsule(cx, cy, length, width, angle)
    extra_paths[control] = "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in poly) + " Z"

def round_rect(cx, cy, length, width, angle, corner, steps=6):
    """A rounded rectangle along an axis, as a polygon (corners as quarter circles)."""
    a = math.radians(angle); ux, uy = math.cos(a), math.sin(a); vx, vy = -uy, ux
    hl, hw, r = length / 2, width / 2, min(corner, width / 2, length / 2)
    pts = []
    for (sa, sb, start) in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        ca, cb = sa * (hl - r), sb * (hw - r)
        for i in range(steps + 1):
            t = math.radians(start + 90 * i / steps)
            la, lb = ca + r * math.cos(t), cb + r * math.sin(t)
            pts.append((cx + ux * la + vx * lb, cy + uy * la + vy * lb))
    return pts

def svg_poly(poly): return "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in poly) + " Z"

designed = {}
for control, (cx, cy, length, width, angle, ridge_count, full_l, full_w) in auto_wheels.items():
    labels.setdefault("roundRects", {})[control] = [cx, cy, length, width, angle, width * 0.45]
    labels.setdefault("ridges", {})[control] = ridge_count
    labels.setdefault("metal", []).append(control)
    spec = labels.get("autoWheel", {}).get(control, {})
    if spec.get("slotVisible", True):
        # A clean designed slot replaces the traced one: a pill just around where the traced slot was, which also
        # hides the traced slot lines.
        sl, sw = spec.get("slotScale", [1.0, 1.0])
        slot_w = full_w * sw + 4
        labels.setdefault("decor", []).append([cx, cy, full_l * sl + 4, slot_w, angle, spec.get("slotCorner", slot_w / 2)])
    else:
        slot_l, slot_w = spec.get("slotScale", [0.86, 0.66])
        labels.setdefault("decor", []).append([cx, cy, full_l * slot_l, full_w * slot_w, angle, width * 0.4])
        labels.setdefault("hiddenDecor", []).append(len(labels["decor"]) - 1)
for control, (cx, cy, length, width, angle, corner) in labels.get("roundRects", {}).items():
    extra_paths[control] = svg_poly(round_rect(cx, cy, length, width, angle, corner))
    designed[control] = (cx, cy, length, width, angle)
decor_paths = [svg_poly(round_rect(*r)) for r in labels.get("decor", [])]
# 'hideLines' [x0, y0, x1, y1, width]: hidden cut-outs along a line that erase traced lines there (a seam that
# should stop short, for example).
for x0, y0, x1, y1, w in labels.get("hideLines", []):
    labels.setdefault("hiddenDecor", []).append(len(decor_paths))
    decor_paths.append(svg_poly(round_rect((x0 + x1) / 2, (y0 + y1) / 2, math.hypot(x1 - x0, y1 - y0), w,
                                           math.degrees(math.atan2(y1 - y0, x1 - x0)), w / 2)))
for path in quad_cutouts:
    labels.setdefault("hiddenDecor", []).append(len(decor_paths))
    decor_paths.append(path)

boxes = labels.get("clearStrokesIn", [])
def in_box(p): return any(x0 <= p[0] <= x1 and y0 <= p[1] <= y1 for x0, y0, x1, y1 in boxes)
hull_points = {}
for control, (x0, y0, x1, y1) in labels.get("hulls", {}).items():
    inside = [p for s in traced["strokes"] for p in points(s) if x0 <= p[0] <= x1 and y0 <= p[1] <= y1]
    if len(inside) < 3:
        sys.exit(f"{control}: no detail lines inside its box")
    poly = grow(hull(inside), 5)
    extra_paths[control] = "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in poly) + " Z"
    hull_points[control] = (poly, inside)
for control, path in extra_paths.items():
    hotspots.append({"id": control, "path": path})
# Evenly spaced ridges across each wheel: lines across the wheel's long axis, bunching toward the ends
# like a cylinder seen from above. The app clips them to the wheel.
ridges = {}
for control, count in labels.get("ridges", {}).items():
    if control in designed:
        cx, cy, length, width, angle = designed[control]
        a = math.radians(angle); ux, uy = math.cos(a), math.sin(a); vx, vy = -uy, ux
        lines = []
        for i in range(1, count):
            f = 0.5 - 0.5 * math.cos(math.pi * i / count)
            t = -length / 2 + length * f
            px, py = cx + ux * t, cy + uy * t
            w = width / 2 * labels.get("autoWheel", {}).get(control, {}).get("ridgeSpan", 0.62)   # tread grooves stop short of the edges
            lines.append(f"M{px - vx * w:.1f} {py - vy * w:.1f} L{px + vx * w:.1f} {py + vy * w:.1f}")
        ridges[control] = lines
        continue
    poly, inside = hull_points[control]
    mx = sum(x for x, _ in inside) / len(inside); my = sum(y for _, y in inside) / len(inside)
    sxx = sum((x - mx) ** 2 for x, _ in inside); syy = sum((y - my) ** 2 for _, y in inside)
    sxy = sum((x - mx) * (y - my) for x, y in inside)
    a = 0.5 * math.atan2(2 * sxy, sxx - syy); ux, uy = math.cos(a), math.sin(a); vx, vy = -uy, ux
    along = [(x - mx) * ux + (y - my) * uy for x, y in poly]; across = [(x - mx) * vx + (y - my) * vy for x, y in poly]
    lo, hi, w = min(along), max(along), max(abs(v) for v in across) + 4
    lines = []
    for i in range(1, count):
        f = 0.5 - 0.5 * math.cos(math.pi * i / count)
        t = lo + (hi - lo) * f
        cx, cy = mx + ux * t, my + uy * t
        lines.append(f"M{cx - vx * w:.1f} {cy - vy * w:.1f} L{cx + vx * w:.1f} {cy + vy * w:.1f}")
    ridges[control] = lines

split = labels.get("split")
designed_arcs = []
if split:
    (nx, ny), (tx, ty) = split["nose"], split["tail"]
    L = math.hypot(tx - nx, ty - ny); fx, fy = (tx - nx) / L, (ty - ny) / L     # forward = toward the tail
    lx, ly = -fy, fx                                                               # the hand's left, seen from above (front up = screen left)
    cxp, cyp = nx + fx * L * split["cut"], ny + fy * L * split["cut"]
    far = 3000
    bow0, span0 = split.get("bow", 60), split.get("span", 330)
    def arc_point(t):   # t from -1 (one end) to 1 (other end), along the same arc as the drawn cut
        a = (cxp - lx * span0 - fx * bow0, cyp - ly * span0 - fy * bow0); c = (cxp + fx * bow0, cyp + fy * bow0)
        b = (cxp + lx * span0 - fx * bow0, cyp + ly * span0 - fy * bow0); u = (t + 1) / 2
        return ((1 - u) ** 2 * a[0] + 2 * (1 - u) * u * c[0] + u * u * b[0], (1 - u) ** 2 * a[1] + 2 * (1 - u) * u * c[1] + u * u * b[1])
    def poly(side):
        # In front of the cut arc, on one side of the seam.
        half = [arc_point(side * i / 10) for i in range(0, 11)]   # from the middle out to this side's end
        sx, sy = lx * side, ly * side
        end = half[-1]
        return ([(nx - fx * far, ny - fy * far)] + half +
                [(end[0] + sx * far, end[1] + sy * far), (end[0] + sx * far - fx * far * 2, end[1] + sy * far - fy * far * 2)])
    region_path = " ".join(by_id[i] for i in split["regions"])
    if split.get("trimSeam") and len(split["regions"]) == 2:
        # The traced seam between the two button regions stops at the cut: hide it behind the cut, but not
        # where it meets the rim.
        a_pts, b_pts = (pts_of(by_id[i]) for i in split["regions"])
        outline_pts = pts_of(traced["outline"])
        along = lambda p: (p[0] - cxp) * fx + (p[1] - cyp) * fy
        whole = sorted((p for p in a_pts if min(math.hypot(p[0] - q[0], p[1] - q[1]) for q in b_pts) < 8), key=along)
        # Start exactly just behind the cut: add a point on the seam where it crosses the cut.
        start = 10
        for p0, p1 in zip(whole, whole[1:]):
            if along(p0) <= start < along(p1):
                t = (start - along(p0)) / (along(p1) - along(p0))
                whole.append((p0[0] + (p1[0] - p0[0]) * t, p0[1] + (p1[1] - p0[1]) * t))
        seam = sorted((p for p in whole if along(p) >= start - 0.01
                       and min(math.hypot(p[0] - q[0], p[1] - q[1]) for q in outline_pts) > 34), key=along)
        for p0, p1 in zip(seam, seam[1:]):
            labels.setdefault("hiddenDecor", []).append(len(decor_paths))
            decor_paths.append(svg_poly(round_rect((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, math.hypot(p1[0] - p0[0], p1[1] - p0[1]) + 14, 14,
                                                   math.degrees(math.atan2(p1[1] - p0[1], p1[0] - p0[0])), 7)))
    for control, side in (("left", 1), ("right", -1)):
        hotspots.append({"id": control, "path": region_path, "clip": svg_poly(poly(side))})
    if split.get("drawSeam", True):
        labels.setdefault("lines", []).append([nx - fx * 40, ny - fy * 40, cxp, cyp])
    # The cut where the buttons end: an arc across the body, its ends swept forward so it curves toward the back
    # in the middle. The renderer clips it to the body.
    bow, span = split.get("bow", 60), split.get("span", 330)
    designed_arcs.append([cxp - lx * span - fx * bow, cyp - ly * span - fy * bow, cxp + fx * bow, cyp + fy * bow,
                          cxp + lx * span - fx * bow, cyp + ly * span - fy * bow])

DEFAULT_LABELS = {"left": "Left button", "right": "Right button", "middle": "Wheel (click and scroll)", "back": "Back button",
                  "forward": "Forward button", "gesture": "Gesture button", "smartshift": "SmartShift button", "thumbwheel": "Thumb wheel",
                  "dpi": "DPI button", "back2": "Back button (right side)", "forward2": "Forward button (right side)", "ball": "Trackball",
                  **{f"side{i}": f"Side button {i}" for i in range(1, 13)}}
DEFAULT_BUTTONS = {"left": 0, "right": 1, "middle": 2, "back": 3, "forward": 4, "gesture": 24, "smartshift": 25, "thumbwheel": 26}
DEFAULT_STYLES = {"left": "shellRegion", "right": "shellRegion", "middle": "wheel", "thumbwheel": "thumbWheel", "gesture": "pad", "ball": "pad"}
for h in hotspots:
    h["style"] = labels.get("styles", {}).get(h["id"], DEFAULT_STYLES.get(h["id"], "button"))
    h["label"] = labels.get("labels", {}).get(h["id"], DEFAULT_LABELS.get(h["id"], h["id"]))
    button = labels.get("buttons", {}).get(h["id"], DEFAULT_BUTTONS.get(h["id"]))
    if button is not None:
        h["button"] = button
# Every region gets a grey tone (largest first, so small parts sit on top), then the hand-drawn extras.
tones = labels.get("tones", {})
fills = [{"path": r["path"], "tone": tones.get(str(r["id"]), labels.get("defaultTone", 0.3))}
         for r in sorted(traced["regions"], key=lambda r: -r["area"])]
for control, path in extra_paths.items():
    fills.append({"path": path, "tone": labels.get("extraTones", {}).get(control, 0.5), "metal": control in labels.get("metal", [])})
def stroke_len(ps): return sum(math.hypot(ps[i + 1][0] - ps[i][0], ps[i + 1][1] - ps[i][1]) for i in range(len(ps) - 1))
# Tiny traced fragments (specks left between parts) are dropped.
strokes = [s for s in traced["strokes"] if not any(in_box(p) for p in points(s)) and stroke_len(points(s)) >= labels.get("minStroke", 24)]
def inside_poly(p, poly):
    x, y = p; c = False
    for i in range(len(poly)):
        (x0, y0), (x1, y1) = poly[i - 1], poly[i]
        if (y0 > y) != (y1 > y) and x < x0 + (y - y0) * (x1 - x0) / (y1 - y0):
            c = not c
    return c
# Designed straight lines stop at designed slots (a seam never runs across the wheel).
slot_polys = [pts_of(d) for d in decor_paths]
designed_lines = []
for x0, y0, x1, y1 in labels.get("lines", []):
    n = 240; run = None
    for k in range(n + 1):
        t = k / n; p = (x0 + (x1 - x0) * t, y0 + (y1 - y0) * t)
        if not any(inside_poly(p, poly) for poly in slot_polys):
            run = run or p; last = p
        elif run:
            designed_lines.append(f"M{run[0]:.1f} {run[1]:.1f} L{last[0]:.1f} {last[1]:.1f}"); run = None
    if run and run != last:
        designed_lines.append(f"M{run[0]:.1f} {run[1]:.1f} L{last[0]:.1f} {last[1]:.1f}")
# The button cut is kept only where it crosses the top surface (the split regions), so it ends exactly at the
# surface's edge instead of running over side buttons.
top_polys = [pts_of(by_id[i]) for i in split["regions"]] if split else []
for a, b, c, d, e, f in designed_arcs:
    samples = [((1 - t) ** 2 * a + 2 * (1 - t) * t * c + t * t * e, (1 - t) ** 2 * b + 2 * (1 - t) * t * d + t * t * f)
               for t in (k / 120 for k in range(121))]
    keep = [any(inside_poly(q, poly) for poly in top_polys) and not any(inside_poly(q, poly) for poly in slot_polys) for q in samples]
    run = []
    for q, k in zip(samples + [None], keep + [False]):
        if k:
            run.append(q)
        elif run:
            if len(run) > 3:
                designed_lines.append("M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in run))
            run = []
# Designed shapes are marked, and designed slots are cut-outs: traced lines are clipped at their edge.
for f in fills:
    if f["path"] in extra_paths.values():
        f["designed"] = True
hidden = set(labels.get("hiddenDecor", []))
for i, path in enumerate(decor_paths):
    fills.insert(0, {"path": path, "tone": 0.2, "designed": True, "cutout": True, "hidden": i in hidden})
for f in fills:
    for control, path in extra_paths.items():
        if f["path"] == path and control in ridges:
            f["ridges"] = ridges[control]
out = {"size": traced["size"], "outline": traced["outline"], "strokes": strokes, "lines": designed_lines, "hotspots": hotspots, "fills": fills,
       "straight": bool(labels.get("faceted")), "rotate": labels.get("rotate", 0), "source": "Glide's own line drawing (generated for Glide, traced to vectors). No third-party artwork."}
json.dump(out, open(sys.argv[3], "w"), separators=(",", ":"))
print(f"{len(hotspots)} hotspots, {len(traced['strokes'])} strokes")
