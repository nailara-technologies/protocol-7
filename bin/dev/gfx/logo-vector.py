#!/usr/bin/env python3

import argparse
import math
import shutil
import subprocess
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, maximum_filter
from scipy.optimize import least_squares

ROOT = Path(__file__).resolve().parents[3]
CANONICAL = 512
CENTER = CANONICAL / 2
SOURCE_PATHS = [
    "data/gfx/logos/nailara.png",
    "data/gfx/logos/nailara_logo.trans-dark.png",
    "data/gfx/nailara/iterations/nailara-fit-tied-rings.png",
    "data/gfx/nailara/iterations/nailara-fit-two-circle-y.png",
]
FIT_SOURCE_INDICES = [2, 3]
## ridge sample window around one arm [ north, axis at -90 deg ], 512 px
FIT_RADIUS_MIN = 122
FIT_ASSIGN_PX = 4.5
FIT_ROUNDS = 4

def load_score(path):
    image = np.asarray(Image.open(path).convert("RGBA"), dtype=np.float64)
    alpha = image[..., 3] / 255.0
    score = image[..., :3].max(axis=2) * alpha
    height, width = score.shape
    return score, [width / 2, height / 2]


def warp_north(score, center, angle):
    height, width = score.shape
    scale = CANONICAL / width
    matrix = cv2.getRotationMatrix2D(tuple(center), float(angle + 90), scale)
    matrix[:, 2] += CENTER - np.asarray(center)
    return cv2.warpAffine(
        score,
        matrix,
        (CANONICAL, CANONICAL),
        flags=cv2.INTER_CUBIC,
        borderMode=cv2.BORDER_CONSTANT,
        borderValue=0,
    )



def ridge_points(path, threshold):
    ## stroke centres of the line mask : the 8 arms rotated north, median, local maxima
    ## of the distance transform, mirrored across the arm axis [ left half frame ]
    score, center = load_score(path)
    masks = [warp_north(score, center, angle) >= threshold for angle in np.arange(8) * 45]
    mask = np.median(np.stack(masks).astype(np.uint8), axis=0) >= 0.5
    distance = distance_transform_edt(mask)
    ridge = mask & (distance >= maximum_filter(distance, size=3)) & (distance >= 1.5)
    yy, xx = np.nonzero(ridge)
    points = np.stack([xx, yy], axis=1).astype(np.float64)
    mirrored = points.copy()
    mirrored[:, 0] = 2 * CENTER - mirrored[:, 0]
    return np.concatenate([points, mirrored])


def polar_point(radius, angle):
    radians = math.radians(angle)
    return np.array(
        [CENTER + radius * math.cos(radians), CENTER + radius * math.sin(radians)]
    )


def mirror_x(point):
    return np.array([2 * CENTER - point[0], point[1]])


def cross_2d(start, end):
    return float(start[0] * end[1] - start[1] * end[0])


def rings(config):
    ## the two largest full rings : the only free sizes, everything else derives from them
    return (
        float(config["logo.vector.ring.outer.radius.512"]),
        float(config["logo.vector.ring.inner.radius.512"]),
    )


def ring_radius(config, which, outer, inner):
    ## outer \ inner ring radius, or band = the gap between them [ outer - inner ]
    return {"outer": outer, "inner": inner, "band": outer - inner}[config[which]]


def arm_circles(config):
    ## the circles of the left half of the north arm [ axis -90 deg ] : name -> centre, radius
    outer, inner = rings(config)
    circles = {}
    for name in ["flank", "tip-mask"]:
        prefix = f"logo.vector.arm.{name}"
        radius = ring_radius(config, f"{prefix}.radius.ring", outer, inner)
        radius *= float(config[f"{prefix}.radius.ratio"])
        angle = -90 + float(config[f"{prefix}.centre.offset.deg"])
        mode = config[f"{prefix}.centre.distance"]
        if mode == "concentric":
            ## a circle mask around the whole logo
            distance = 0.0
        elif mode == "orthogonal":
            ## centre distance where the circle meets the attachment ring at 90 deg
            base = ring_radius(config, "logo.vector.arm.base.ring", outer, inner)
            distance = math.sqrt(base * base + radius * radius)
        else:
            unit = ring_radius(config, f"{prefix}.centre.distance.ring", outer, inner)
            distance = unit * float(mode)
        circles[name] = (polar_point(distance, angle), radius)
    ## prong inner side : the flank circle offset outward by the prong width [ same centre,
    ## radius + band x ratio ] ; it and its mirror cross on the axis = the sharp V point
    prefix = "logo.vector.arm.prong-inner"
    flank_centre, flank_radius = circles[config[f"{prefix}.offset.of"]]
    width = ring_radius(config, f"{prefix}.width.ring", outer, inner)
    width *= float(config[f"{prefix}.width.ratio"])
    circles["prong-inner"] = (flank_centre, flank_radius + width)
    ## v mask : a concentric ring that cuts the drawn stroke at the miter tip of the V point
    ## into a short flat bottom [ the stroke centres keep the sharp V ] [ radius = ring x ratio + offset in line widths ]
    prefix = "logo.vector.arm.v-mask"
    mask = ring_radius(config, f"{prefix}.radius.ring", outer, inner)
    mask *= float(config[f"{prefix}.radius.ratio"])
    mask += float(config.get(f"{prefix}.radius.offset.line", 0)) * float(config["logo.vector.line.width.512.px"])
    circles["v-mask"] = (np.array([CENTER, CENTER]), mask)
    base = ring_radius(config, "logo.vector.arm.base.ring", outer, inner)
    circles["base"] = (np.array([CENTER, CENTER]), base)
    return circles


def intersect(first, second, hint):
    ## the intersection of two circles nearest to hint
    (c0, r0), (c1, r1) = first, second
    delta = c1 - c0
    distance = float(np.linalg.norm(delta))
    along = (r0 * r0 - r1 * r1 + distance * distance) / (2 * distance)
    height = math.sqrt(max(r0 * r0 - along * along, 0.0))
    middle = c0 + along * delta / distance
    normal = np.array([-delta[1], delta[0]]) / distance
    options = [middle + height * normal, middle - height * normal]
    return min(options, key=lambda point: float(np.linalg.norm(point - hint)))


def arm_corners(config):
    ## corners where the arcs meet, left half then mirrored : all sharp
    circles = arm_circles(config)
    flank, tip_mask, prong, base = (
        circles["flank"], circles["tip-mask"], circles["prong-inner"], circles["base"]
    )
    base_left = intersect(flank, base, polar_point(base[1], -97))
    tip_outer = intersect(flank, tip_mask, polar_point(190, -108))
    tip_inner = intersect(tip_mask, prong, polar_point(188, -97))
    ## the v mask cuts the drawn miter tip of the V at its radius : the stroke centre runs a
    ## flat concentric arc half a line width outside it, the miter joins give the cut edges
    ## [ cairosvg ignores clip holes and masks, so the cut lives in the path ]
    line = float(config["logo.vector.line.width.512.px"])
    flat_ring = (circles["v-mask"][0], circles["v-mask"][1] + line / 2)
    circles["v-flat"] = flat_ring
    v_flat = intersect(prong, flat_ring, polar_point(flat_ring[1], -91))
    ## a mask deeper than the V point less half a line : the flat arc would lie inside the
    ## crossed prong arcs, so the path keeps the sharp V and a clip cuts the miter tip [ v12 ]
    mirror = (mirror_x(prong[0]), prong[1])
    v_point = intersect(prong, mirror, polar_point(160, -90))
    if flat_ring[1] < float(np.hypot(*(v_point - CENTER))):
        v_flat = v_point
        circles["v-clip"] = circles["v-mask"]
    return circles, [base_left, tip_outer, tip_inner, v_flat]


def arc_to(centre, radius, start, end, inside=None):
    ## svg arc on a circle from start to end : the minor arc, or the one away from inside
    sweep = 1 if cross_2d(start - centre, end - centre) > 0 else 0
    return (
        f"A {radius:.6f} {radius:.6f} 0 0 {sweep} {end[0]:.6f} {end[1]:.6f}"
    )


def arm_svg_path(config):
    ## base on the attachment ring -> flank -> tip mask -> prong inner side -> flat above the v mask, mirrored back
    circles, corners = arm_corners(config)
    base_left, tip_outer, tip_inner, v_flat = corners
    flank, tip_mask, prong, base = (
        circles["flank"], circles["tip-mask"], circles["prong-inner"], circles["base"]
    )
    mirror = lambda circle: (mirror_x(circle[0]), circle[1])
    chunks = [f"M {base_left[0]:.6f} {base_left[1]:.6f}"]
    chunks.append(arc_to(*flank, base_left, tip_outer))
    chunks.append(arc_to(*tip_mask, tip_outer, tip_inner))
    chunks.append(arc_to(*prong, tip_inner, v_flat))
    if "v-clip" not in circles:
        chunks.append(arc_to(*circles["v-flat"], v_flat, mirror_x(v_flat)))
    chunks.append(arc_to(*mirror(prong), mirror_x(v_flat), mirror_x(tip_inner)))
    chunks.append(arc_to(*mirror(tip_mask), mirror_x(tip_inner), mirror_x(tip_outer)))
    chunks.append(arc_to(*mirror(flank), mirror_x(tip_outer), mirror_x(base_left)))
    chunks.append(arc_to(*base, mirror_x(base_left), base_left))
    chunks.append("Z")
    return " ".join(chunks)


def circle_rms(points, centre, radius):
    residual = np.hypot(points[:, 0] - centre[0], points[:, 1] - centre[1]) - radius
    return float(np.sqrt(np.mean(residual**2))), residual


def fit_circles(config):
    ## assign ridge points to the nearest arm circle and report the rms : since v10 every
    ## circle derives from the two rings, the cfg leaves no free value to refit
    points = np.concatenate(
        [
            ridge_points(ROOT / SOURCE_PATHS[index], int(config["logo.vector.fit.mask.threshold"]))
            for index in FIT_SOURCE_INDICES
        ]
    )
    radius = np.hypot(points[:, 0] - CENTER, points[:, 1] - CENTER)
    points = points[radius >= FIT_RADIUS_MIN]
    outer, inner = rings(config)
    names = ["flank", "tip-mask", "prong-inner"]
    report = {}
    for _ in range(FIT_ROUNDS):
        circles = arm_circles(config)
        distances = np.stack(
            [np.abs(circle_rms(points, *circles[name])[1]) for name in names], axis=1
        )
        label = distances.argmin(axis=1)
        near = distances.min(axis=1) <= FIT_ASSIGN_PX
        groups = {name: points[near & (label == index)] for index, name in enumerate(names)}
    circles = arm_circles(config)
    for name in names:
        rms, _ = circle_rms(groups[name], *circles[name])
        ## free reference : an unconstrained least squares circle on the same points
        x, y = groups[name][:, 0], groups[name][:, 1]
        solve = np.linalg.lstsq(np.stack([x, y, np.ones_like(x)], 1), x * x + y * y, rcond=None)[0]
        free_centre = solve[:2] / 2
        free_radius = math.sqrt(solve[2] + free_centre.dot(free_centre))
        free_rms, _ = circle_rms(groups[name], free_centre, free_radius)
        report[name] = (len(groups[name]), rms, free_centre, free_radius, free_rms)
    return config, report


def describe(centre, radius):
    distance = math.hypot(centre[0] - CENTER, centre[1] - CENTER)
    angle = math.degrees(math.atan2(centre[1] - CENTER, centre[0] - CENTER))
    return distance, angle, radius


def read_config(path):
    values = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#") or " = " not in line:
            continue
        key, value = line.split(" = ", 1)
        values[key.strip()] = value.strip().strip("'")
    return values


def composite_black(image):
    rgba = np.asarray(image.convert("RGBA"), dtype=np.float64)
    alpha = rgba[..., 3:4] / 255.0
    return rgba[..., :3] * alpha


def compare(reference_path, rendered_path, diff_path):
    reference = Image.open(reference_path).convert("RGBA")
    rendered = Image.open(rendered_path).convert("RGBA")
    reference_rgb = composite_black(reference)
    rendered_rgb = composite_black(rendered)
    delta = np.abs(reference_rgb - rendered_rgb)
    reference_core = reference_rgb.max(axis=2) >= 192
    rendered_core = rendered_rgb.max(axis=2) >= 192
    intersection = np.logical_and(reference_core, rendered_core).sum()
    union = np.logical_or(reference_core, rendered_core).sum()
    to_reference = distance_transform_edt(~reference_core)
    to_rendered = distance_transform_edt(~rendered_core)
    distances = np.concatenate(
        [to_reference[rendered_core], to_rendered[reference_core]]
    )
    amplified = np.clip(delta * 4, 0, 255).astype(np.uint8)
    Image.fromarray(amplified, "RGB").save(diff_path)
    return {
        "mae": float(delta.mean()),
        "rmse": float(np.sqrt(np.mean((reference_rgb - rendered_rgb) ** 2))),
        "iou": float(intersection / union * 100) if union else 100.0,
        "distance_mean": float(distances.mean()),
        "distance_median": float(np.median(distances)),
        "within_two": float((distances <= 2).mean() * 100),
    }


def write_side_by_side(reference_path, rendered_path, output_path, scale):
    reference = composite_black(Image.open(reference_path))
    rendered = composite_black(Image.open(rendered_path))
    joined = np.concatenate([reference, rendered], axis=1).astype(np.uint8)
    image = Image.fromarray(joined, "RGB")
    image.resize(
        (image.width * scale, image.height * scale), Image.Resampling.NEAREST
    ).save(output_path)


def render_svg(svg_path, rendered_path, size):
    try:
        import cairosvg

        cairosvg.svg2png(
            url=str(svg_path),
            write_to=str(rendered_path),
            output_width=size,
            output_height=size,
        )
        return "cairosvg"
    except ImportError:
        rsvg = shutil.which("rsvg-convert")
        if rsvg is None:
            raise RuntimeError("check mode requires cairosvg or rsvg-convert")
        subprocess.run(
            [
                rsvg,
                "-w",
                str(size),
                "-h",
                str(size),
                "-o",
                str(rendered_path),
                str(svg_path),
            ],
            check=True,
        )
        return "rsvg-convert"


CFG_TEMPLATE = """## nailara vector logo, construction in the owner's order [ v12 ] ##
## 1. the two largest full rings exist first : their radii are the only free sizes
## 2. the arm outlines are copies of those rings, offset and cut by masks : every arm circle
##    is ring radius x ratio, its centre an offset [ angle from the arm axis, distance as a
##    multiple of a ring radius ] ; arcs meet in sharp corners
## 3. the finished level is cloned, scaled by nest.scale and rotated by nest.rotate.deg
logo.vector.canvas.px = 512
logo.vector.original.px = 128
logo.vector.center.x = 256.000000
logo.vector.center.y = 256.000000
logo.vector.arm.symmetry = 8
logo.vector.arm.angle.deg = 45.000000
## the two largest full rings [ stroke centres, 512 px ] : outer = ring the arms attach to
logo.vector.ring.outer.radius.512 = {outer:.6f}
logo.vector.ring.inner.radius.512 = {inner:.6f}
## circle keys describe the left half of the north arm, the right half is the mirror :
##   radius.ring + radius.ratio = which ring the circle copies, at what size [ band = outer - inner ]
##   centre.offset.deg = centre angle from the arm axis [ negative = left, 45 = neighbour axis ]
##   centre.distance = multiple of centre.distance.ring, 'concentric' = the logo centre, or
##   'orthogonal' = derived so the circle meets base.ring at 90 deg [ d = sqrt( r_ring^2 + r_circle^2 ) ]
## the arm base is an arc of this ring [ concentric mask between the two flank corners ]
logo.vector.arm.base.ring = outer
## flank : inner ring copy centred on the neighbour arm axis, orthogonal to the outer ring ;
## one such circle around each arm cuts the facing flanks of both arms beside it
logo.vector.arm.flank.radius.ring = inner
logo.vector.arm.flank.radius.ratio = 1.000000
logo.vector.arm.flank.centre.offset.deg = -45.000000
logo.vector.arm.flank.centre.distance = orthogonal
logo.vector.arm.flank.centre.distance.ring = outer
## tip mask : one circle concentric with the logo around the whole of it, cuts all 16 tips ;
## outer ring x 13 \\ 8 [ the logo fits a circle mask of this radius, stroke centres ]
logo.vector.arm.tip-mask.radius.ring = outer
logo.vector.arm.tip-mask.radius.ratio = 1.625000
logo.vector.arm.tip-mask.centre.offset.deg = 0.000000
logo.vector.arm.tip-mask.centre.distance = concentric
logo.vector.arm.tip-mask.centre.distance.ring = outer
## prong inner side : each prong is a band of constant width bent like its outer outline, so
## its inner side is the flank circle offset outward by the prong width : same centre,
## radius = flank + band x 9 \\ 8. the left one and its mirror cross on the arm axis in the
## sharp V point of the gap [ r 158.92, measured on the sources ~159 ]
logo.vector.arm.prong-inner.offset.of = flank
logo.vector.arm.prong-inner.width.ring = band
logo.vector.arm.prong-inner.width.ratio = {prong_width_ratio:.6f}
## v mask : a concentric ring cuts the drawn miter tip of the V into a short flat bottom [ v12 ] :
## the flat ink edge lies half a line inside outer x 11 \\ 8 = 157.61, i.e. 11 \\ 8 R3 is the
## stroke centre of the flat [ like the 13 \\ 8 tip mask ] ; ink edge 153.91, measured 154.07 on the 128 sources.
## deeper than the V point less half a line, so the path keeps the sharp v10 V and a clip
## [ frame less a slot on the arm axis ending in the mask arc, no hole ] cuts the miter tip
logo.vector.arm.v-mask.radius.ring = {vmask_ring}
logo.vector.arm.v-mask.radius.ratio = {vmask_ratio:.6f}
logo.vector.arm.v-mask.radius.offset.line = {vmask_line:.6f}
logo.vector.arm.v-mask.centre.distance = concentric
## nested level : the whole outer level, strokes included, scaled and rotated
logo.vector.nest.scale = 0.420000
logo.vector.nest.rotate.deg = 22.500000
logo.vector.line.color = '#f3f3ff'
logo.vector.line.width.original.px = 1.850000
logo.vector.line.width.512.px = 7.400000
## fit : stroke-centre ridge points of the 8 aligned arms of both sources, mirrored ;
## rms in px at 512 per circle [ assigned points within {assign} px ]
logo.vector.fit.flank.rms.px = {flank_rms:.6f}
logo.vector.fit.tip-mask.rms.px = {tip_rms:.6f}
logo.vector.fit.prong-inner.rms.px = {prong_rms:.6f}
logo.vector.fit.best = 'data/gfx/nailara/iterations/nailara-fit-two-circle-y.png'
logo.vector.fit.source.0 = 'data/gfx/nailara/iterations/nailara-fit-tied-rings.png'
logo.vector.fit.source.1 = 'data/gfx/nailara/iterations/nailara-fit-two-circle-y.png'
logo.vector.fit.mask.threshold = 224
logo.vector.fit.mask.arms-per-source = 8
"""


def write_config(path, config, report):
    outer, inner = rings(config)
    path.write_text(
        CFG_TEMPLATE.format(
            outer=outer,
            inner=inner,
            prong_width_ratio=float(config["logo.vector.arm.prong-inner.width.ratio"]),
            vmask_ring=config["logo.vector.arm.v-mask.radius.ring"],
            vmask_ratio=float(config["logo.vector.arm.v-mask.radius.ratio"]),
            vmask_line=float(config.get("logo.vector.arm.v-mask.radius.offset.line", 0)),
            assign=FIT_ASSIGN_PX,
            flank_rms=report["flank"][1],
            tip_rms=report["tip-mask"][1],
            prong_rms=report["prong-inner"][1],
        ),
        encoding="utf-8",
    )


def v_clip_svg(config):
    ## clip region without holes [ cairosvg ignores them ] : the whole frame less a slot on
    ## the north arm axis from the frame bottom up to an arc at the v mask radius [ the ring circles are drawn apart ]
    circles, _ = arm_corners(config)
    if "v-clip" not in circles:
        return "", ""
    radius = circles["v-clip"][1]
    half = 8.0
    edge = CENTER - math.sqrt(radius * radius - half * half)
    left, right = CENTER - half, CENTER + half
    shape = (
        f"M 0 0 L 512 0 L 512 512 L {right:.6f} 512 L {right:.6f} {edge:.6f} "
        f"A {radius:.6f} {radius:.6f} 0 0 0 {left:.6f} {edge:.6f} L {left:.6f} 512 L 0 512 Z"
    )
    clip = f'    <clipPath id="nailara-v-mask" clipPathUnits="userSpaceOnUse"><path d="{shape}" /></clipPath>\n'
    return clip, ' clip-path="url(#nailara-v-mask)"'


def build_svg(config):
    path = arm_svg_path(config)
    clip, clip_attr = v_clip_svg(config)
    colour = config["logo.vector.line.color"]
    width = float(config["logo.vector.line.width.512.px"])
    scale = float(config["logo.vector.nest.scale"])
    rotate = float(config["logo.vector.nest.rotate.deg"])
    outer, inner = rings(config)
    band_rings = "\n".join(
        f'      <circle cx="256" cy="256" r="{radius:.6f}" />' for radius in [inner, outer]
    )
    arms = "\n".join(
        f'      <path id="nailara-arm-{angle}" d="{path}" transform="rotate({angle} 256 256)"{clip_attr} />'
        for angle in range(0, 360, 45)
    )
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 512 512">
  <defs>
{clip}    <g id="nailara-level" fill="none" stroke="{colour}" stroke-width="{width:g}" stroke-linecap="square" stroke-linejoin="miter">
{band_rings}
{arms}
    </g>
  </defs>
  <use id="nailara-outer" href="#nailara-level" />
  <g id="nailara-nesting">
    <use href="#nailara-level" transform="translate(256 256) rotate({rotate:g}) scale({scale:g}) translate(-256 -256)" />
  </g>
</svg>
"""


def write_notch_zoom(reference_path, rendered_path, output_path, scale=3):
    ## top arm gap, source left, render right, nearest neighbour zoom
    box = (181, 60, 331, 190)
    halves = [composite_black(Image.open(path).convert("RGBA").resize((CANONICAL, CANONICAL)))
              for path in [reference_path, rendered_path]]
    crops = [half[box[1]:box[3], box[0]:box[2]] for half in halves]
    gap = np.full((crops[0].shape[0], 4, 3), 80.0)
    image = Image.fromarray(np.concatenate([crops[0], gap, crops[1]], axis=1).astype(np.uint8), "RGB")
    image.resize((image.width * scale, image.height * scale), Image.Resampling.NEAREST).save(output_path)


def write_overlay(config, source_path, output_path):
    ## fitted circles drawn thin in colour over the original, all 8 arms, both halves
    base = composite_black(Image.open(source_path)).astype(np.uint8)
    scale = 2
    image = cv2.resize(
        np.ascontiguousarray(base[..., ::-1]), None, fx=scale, fy=scale,
        interpolation=cv2.INTER_NEAREST,
    )
    image = (image * 0.55).astype(np.uint8)
    colours = {"flank": (60, 220, 60), "tip-mask": (0, 200, 255), "prong-inner": (0, 120, 255), "v-mask": (255, 0, 255), "base": (255, 200, 0)}
    circles, corners = arm_corners(config)
    outer, inner = rings(config)
    for radius in [inner, outer]:
        cv2.circle(image, (CANONICAL, CANONICAL), int(round(radius * scale)), (255, 200, 0), 1, cv2.LINE_AA)
    for arm in range(8):
        turn = math.radians(arm * 45)
        for name, (centre, radius) in circles.items():
            if name in ("base", "v-flat", "v-clip") or (name == "v-mask" and (arm or mirrored)):
                continue
            for mirrored in [False, True]:
                point = mirror_x(centre) if mirrored else centre
                offset = point - CENTER
                x = CENTER + offset[0] * math.cos(turn) - offset[1] * math.sin(turn)
                y = CENTER + offset[0] * math.sin(turn) + offset[1] * math.cos(turn)
                cv2.circle(
                    image, (int(round(x * scale)), int(round(y * scale))),
                    int(round(radius * scale)), colours[name], 1, cv2.LINE_AA,
                )
    for corner in corners + [mirror_x(point) for point in corners]:
        cv2.circle(image, tuple(int(round(v * scale)) for v in corner), 3, (0, 0, 255), -1)
    cv2.imwrite(str(output_path), image)


def check_line(name, size, metrics):
    print(
        f"check {name} size {size} mae {metrics['mae']:.6f} "
        f"rmse {metrics['rmse']:.6f} core-iou {metrics['iou']:.4f}% "
        f"core-distance-mean {metrics['distance_mean']:.6f} "
        f"core-distance-median {metrics['distance_median']:.6f} "
        f"core-within-2px {metrics['within_two']:.4f}%"
    )


def run_checks(svg_path, config, scratch):
    scratch.mkdir(parents=True, exist_ok=True)
    rendered_128 = scratch / "nailara-vector-128.png"
    rendered_512 = scratch / "nailara-vector-512.png"
    renderer = render_svg(svg_path, rendered_128, 128)
    render_svg(svg_path, rendered_512, 512)
    print(f"renderer {renderer} sizes 128,512")
    for index, name in [[0, "nailara"], [1, "nailara-trans-dark"]]:
        metrics = compare(ROOT / SOURCE_PATHS[index], rendered_128, scratch / f"diff-{name}-128.png")
        check_line(name, 128, metrics)
    best_path = ROOT / config["logo.vector.fit.best"]
    metrics_512 = compare(best_path, rendered_512, scratch / "diff-nailara-512.png")
    check_line(best_path.name, 512, metrics_512)
    write_side_by_side(ROOT / SOURCE_PATHS[0], rendered_128, scratch / "compare-v12.png", 3)
    write_side_by_side(best_path, rendered_512, scratch / "compare-v12-512.png", 1)
    write_overlay(config, best_path, scratch / "overlay-v12-circles.png")
    write_notch_zoom(best_path, rendered_512, scratch / "notch-zoom-v12.png")
    for name in ["compare-v12.png", "compare-v12-512.png", "overlay-v12-circles.png", "notch-zoom-v12.png"]:
        print(f"picture data/scratchpad/logo-vector/{name}")


def print_circles(config, report=None):
    outer, inner = rings(config)
    circles, corners = arm_corners(config)
    base = circles["base"][1]
    for name in ["flank", "tip-mask", "prong-inner"]:
        distance, angle, radius = describe(*circles[name])
        orthogonal = base * base + radius * radius - distance * distance
        line = (
            f"circle {name} centre r {distance:.3f} angle {angle:.3f} radius {radius:.3f} "
            f"d/outer {distance / outer:.4f} d/inner {distance / inner:.4f} "
            f"r_ring^2+r^2-d^2 {orthogonal:.1f}"
        )
        if report:
            count, rms, free_centre, free_radius, free_rms = report[name]
            free = describe(free_centre, free_radius)
            line += (
                f" points {count} rms {rms:.3f} | free fit r {free[0]:.3f} angle {free[1]:.3f} "
                f"radius {free[2]:.3f} rms {free_rms:.3f}"
            )
        print(line)
    distance, _, radius = describe(*circles["v-mask"])
    print(f"circle v-mask centre r {distance:.3f} radius {radius:.3f} r/outer {radius / outer:.5f}")
    ## ink flat : the miter tip of the V [ outer stroke edges ] at the mask radius
    line = float(config["logo.vector.line.width.512.px"])
    prong = circles["prong-inner"]
    edge = (prong[0], prong[1] - line / 2)
    flat = 2 * abs(intersect(edge, circles["v-mask"], polar_point(radius, -91))[0] - CENTER)
    print(f"v-mask ink flat width {flat:.3f} = {flat / line:.3f} line widths")
    for label, point in zip(["base", "tip-outer", "tip-inner", "v-flat"], corners):
        distance, angle, _ = describe(point, 0)
        print(f"corner {label} r {distance:.3f} angle {angle:.3f}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=ROOT / "data/gfx/logos/vector/nailara.svg")
    parser.add_argument("--config", type=Path)
    parser.add_argument("--fit", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--scratch", type=Path, default=ROOT / "data/scratchpad/logo-vector")
    args = parser.parse_args()
    output = args.output.resolve()
    config_path = args.config.resolve() if args.config else output.with_suffix(".cfg")
    output.parent.mkdir(parents=True, exist_ok=True)
    config = read_config(config_path)
    if args.fit:
        config, report = fit_circles(config)
        write_config(config_path, config, report)
        print(f"fitted cfg {config_path.relative_to(ROOT)}")
        print_circles(config, report)
        config = read_config(config_path)
    else:
        print_circles(config)
    output.write_text(build_svg(config), encoding="utf-8")
    print(f"svg {output.relative_to(ROOT) if output.is_relative_to(ROOT) else output}")
    if args.check:
        run_checks(output, config, args.scratch.resolve())


if __name__ == "__main__":
    main()

#,,,,,...,...,,,,,..,,.,,,,,,,...,...,,.,,,.,,..,,...,...,,,.,..,,,.,,,,.,,,,,
#L3FG34HGXBZKZI3J5YSMAJLNODEC25KYDT4FVADB45JBPAM7DBGPHAVCM6BZ3QU2CWDYH26WXE7TE
#\\\|WLSKK7TLBKWCLTY37BRPEVWUASXFVXN6VM3X24U6LXQV5WVVUU2 \ / AMOS7 \ YOURUM ::
#\[7]CZJE6CR6AZGKVMOQ6PVVWWD3C3V25CIKCWFBYIVHKCXOFOCCYQDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
