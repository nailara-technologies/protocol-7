#!/usr/bin/env python3

import argparse
import math
import shutil
import subprocess
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter1d

ROOT = Path(__file__).resolve().parents[3]
CANONICAL = 512
CENTER = CANONICAL / 2
RING_RATIOS = [0.200, 0.252, 0.477, 0.597]
NEST_SCALE = 0.42
NEST_ROTATE = 22.5
LINE_WIDTH = 1.85
LOOP_POINTS = 96
POLYGON_TOLERANCE = 1.0
STROKE_SOURCE_INDICES = [0, 1, 2, 4, 5, 6]
SOURCE_PATHS = [
    "data/gfx/logos/nailara.png",
    "data/gfx/logos/nailara_logo.trans-dark.png",
    "data/gfx/logos/nailara.jpg",
    "data/gfx/nailara/nailara-test.png",
    "data/gfx/nailara/iterations/nailara-fit-tied-rings.png",
    "data/gfx/nailara/iterations/nailara-fit-two-circle-y.png",
    "data/gfx/icons/protocol-7/nailara.64x64.png",
]


def load_score(path):
    image = np.asarray(Image.open(path).convert("RGBA"), dtype=np.float64)
    alpha = image[..., 3] / 255.0
    score = image[..., :3].max(axis=2) * alpha
    height, width = score.shape
    yy, xx = np.mgrid[:height, :width]
    dx = xx + 0.5 - width / 2
    dy = yy + 0.5 - height / 2
    radius = np.hypot(dx, dy)
    core = (score >= 192) & (radius > width * 0.30)
    if np.any(core):
        center_x = float((xx[core].min() + xx[core].max()) / 2)
        center_y = float((yy[core].min() + yy[core].max()) / 2)
        if abs(center_x - width / 2) <= 2:
            center_x = width / 2
        if abs(center_y - height / 2) <= 2:
            center_y = height / 2
    else:
        center_x = width / 2
        center_y = height / 2
    return score, [center_x, center_y]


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


def median_silhouette(test_path):
    alpha = np.asarray(Image.open(test_path).getchannel("A"))
    count, labels, stats, centroids = cv2.connectedComponentsWithStats(
        (alpha >= 128).astype(np.uint8), 8
    )
    arms = []
    measured_angles = []
    angles = np.arange(8) * 45
    for index in range(1, count):
        if stats[index, cv2.CC_STAT_AREA] < 2000:
            continue
        centroid = centroids[index]
        if np.hypot(centroid[0] - CENTER, centroid[1] - CENTER) < CANONICAL * 0.2:
            continue
        angle = math.degrees(
            math.atan2(centroid[1] - CENTER, centroid[0] - CENTER)
        )
        snapped = angles[np.argmin(np.abs(((angles - angle + 180) % 360) - 180))]
        component = (labels == index).astype(np.uint8) * 255
        arms.append(warp_north(component, [CENTER, CENTER], snapped))
        measured_angles.append(angle)
    if len(arms) != 8:
        raise RuntimeError(f"expected eight outer arms in {test_path}, found {len(arms)}")
    median = (np.median(np.stack(arms), axis=0) >= 128).astype(np.uint8) * 255
    return median, measured_angles


def line_loop(north, threshold):
    binary = (north >= threshold).astype(np.uint8) * 255
    roi = np.zeros_like(binary)
    roi[50:143, 190:322] = 255
    roi[136:143, :] = 0
    roi[136:143, 238:274] = 255
    binary = cv2.bitwise_and(binary, roi)
    kernel = np.ones((3, 3), np.uint8)
    binary = cv2.morphologyEx(binary, cv2.MORPH_CLOSE, kernel)
    skeleton = cv2.ximgproc.thinning(binary)
    for _ in range(30):
        present = (skeleton > 0).astype(np.uint8)
        neighbors = cv2.filter2D(
            present, -1, kernel, borderType=cv2.BORDER_CONSTANT
        ) - present
        endpoints = ((skeleton > 0) & (neighbors <= 1)).astype(np.uint8) * 255
        if not np.any(endpoints):
            break
        skeleton = cv2.subtract(skeleton, endpoints)
    contours, _ = cv2.findContours(
        skeleton, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE
    )
    if not contours:
        return None
    contour = max(contours, key=len)[:, 0, :].astype(np.float32)
    _, y, width, height = cv2.boundingRect(contour)
    if (
        width < 60
        or height < 45
        or cv2.contourArea(contour) < 800
        or y + height < 125
    ):
        return None
    return contour


def extract_loop(north):
    for threshold in [160, 128, 192, 100]:
        contour = line_loop(north, threshold)
        if contour is not None:
            return contour
    raise RuntimeError("unable to extract a closed Y-band loop")


def resample_closed(points, count):
    following = np.roll(points, -1, axis=0)
    lengths = np.linalg.norm(following - points, axis=1)
    cumulative = np.concatenate([[0], np.cumsum(lengths)])
    targets = np.linspace(0, cumulative[-1], count, endpoint=False)
    result = np.empty((count, 2), dtype=np.float64)
    for axis in range(2):
        values = np.concatenate([points[:, axis], [points[0, axis]]])
        result[:, axis] = np.interp(targets, cumulative, values)
    return result


def aligned_loop(contour):
    if cv2.contourArea(contour, oriented=True) > 0:
        contour = contour[::-1]
    bottom = contour[:, 1].max()
    start = np.argmin(np.where(np.isclose(contour[:, 1], bottom), contour[:, 0], np.inf))
    contour = np.roll(contour, -start, axis=0)
    return resample_closed(contour, LOOP_POINTS)


def polygon_path(points):
    points = points * 128 / CANONICAL
    commands = [f"M {points[0, 0]:.4f} {points[0, 1]:.4f}"]
    commands.extend(f"L {x:.4f} {y:.4f}" for x, y in points[1:])
    commands.append("Z")
    return " ".join(commands)


def rotate_points(points, angle):
    radians = math.radians(angle)
    cosine = math.cos(radians)
    sine = math.sin(radians)
    relative = points - CENTER
    rotated = np.empty_like(relative)
    rotated[:, 0] = relative[:, 0] * cosine - relative[:, 1] * sine
    rotated[:, 1] = relative[:, 0] * sine + relative[:, 1] * cosine
    return rotated + CENTER


def line_color():
    path = ROOT / SOURCE_PATHS[0]
    image = np.asarray(Image.open(path).convert("RGBA"), dtype=np.float64)
    high = image[..., :3].max(axis=2)
    low = image[..., :3].min(axis=2)
    selected = (high > 220) & (image[..., 3] > 200) & (high - low < 45)
    color = np.median(image[..., :3][selected], axis=0).astype(int)
    return "#" + "".join(f"{channel:02x}" for channel in color)


def circle_lines(radii, indent):
    return "\n".join(
        f'{indent}<circle cx="64" cy="64" r="{radius:.6f}" />' for radius in radii
    )


def build_svg(polygon, tip_radius, color):
    radii = [tip_radius * ratio for ratio in RING_RATIOS]
    centre_circles = circle_lines(radii[:2], "      ")
    band_circles = circle_lines(radii[2:], "      ")
    arms = "\n".join(
        f'      <path id="nailara-arm-{angle}" d="{polygon_path(rotate_points(polygon, angle))}" />'
        for angle in range(0, 360, 45)
    )
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
  <defs>
    <g id="nailara-centre-rings" fill="none" stroke="{color}" stroke-width="{LINE_WIDTH:g}">
{centre_circles}
    </g>
    <g id="nailara-level" fill="none" stroke="{color}" stroke-width="{LINE_WIDTH:g}" stroke-linecap="square" stroke-linejoin="miter">
{band_circles}
{arms}
    </g>
  </defs>
  <use id="nailara-centre" href="#nailara-centre-rings" />
  <use id="nailara-outer" href="#nailara-level" />
  <g id="nailara-nesting">
    <use href="#nailara-level" transform="translate(64 64) rotate({NEST_ROTATE:g}) scale({NEST_SCALE:g}) translate(-64 -64)" />
  </g>
</svg>
"""


def write_config(
    path, sources, loop, polygon, samples, tip_radius, color, scale_x, scale_y
):
    stacked = np.stack(samples)
    mad = float(np.median(np.abs(stacked - np.median(stacked, axis=0))))
    lines = [
        "## measured nailara vector Y-band loops ##",
        f"logo.vector.canvas.px = {CANONICAL}",
        "logo.vector.original.px = 128",
        f"logo.vector.center.x = {sources[0]['center'][0]:.6f}",
        f"logo.vector.center.y = {sources[0]['center'][1]:.6f}",
        "logo.vector.arm.symmetry = 8",
        "logo.vector.arm.angle.deg = 45.000000",
        f"logo.vector.arm.samples = {len(samples)}",
        f"logo.vector.arm.loop.points = {LOOP_POINTS}",
        f"logo.vector.arm.polygon.points = {len(polygon)}",
        f"logo.vector.arm.polygon.tolerance.512.px = {POLYGON_TOLERANCE:.2f}",
        f"logo.vector.arm.scale.x = {scale_x:.6f}",
        f"logo.vector.arm.scale.y = {scale_y:.6f}",
        f"logo.vector.arm.tip.original.px = {tip_radius:.6f}",
        f"logo.vector.arm.loop.mad.512.px = {mad:.6f}",
        f"logo.vector.nest.scale = {NEST_SCALE:.2f}",
        f"logo.vector.nest.rotate.deg = {NEST_ROTATE:.1f}",
        "logo.vector.nest.ring.count = 2",
        f"logo.vector.line.color = '{color}'",
        f"logo.vector.line.width.original.px = {LINE_WIDTH:.6f}",
    ]
    for index, ratio in enumerate(RING_RATIOS):
        lines.append(f"logo.vector.ring.{index}.ratio = {ratio:.3f}")
        lines.append(f"logo.vector.ring.{index}.original.px = {tip_radius * ratio:.6f}")
    for index, source in enumerate(sources):
        relative = source["path"].relative_to(ROOT)
        loop_arms = 8 if index in STROKE_SOURCE_INDICES else 0
        lines.extend(
            [
                f"logo.vector.source.{index}.path = '{relative}'",
                f"logo.vector.source.{index}.center.x = {source['center'][0]:.6f}",
                f"logo.vector.source.{index}.center.y = {source['center'][1]:.6f}",
                "logo.vector.source.{index}.angle.deg = 45.000000".format(index=index),
                f"logo.vector.source.{index}.loop-arms = {loop_arms}",
            ]
        )
    points = " ".join(f"{x:.4f},{y:.4f}" for x, y in loop)
    lines.append(f"logo.vector.arm.loop.512 = {points}")
    corners = " ".join(f"{x:.4f},{y:.4f}" for x, y in polygon)
    lines.append(f"logo.vector.arm.polygon.512 = {corners}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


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
    mae = float(delta.mean())
    rmse = float(np.sqrt(np.mean((reference_rgb - rendered_rgb) ** 2)))
    changed = float((delta.max(axis=2) > 12).mean() * 100)
    reference_core = reference_rgb.max(axis=2) >= 192
    rendered_core = rendered_rgb.max(axis=2) >= 192
    intersection = np.logical_and(reference_core, rendered_core).sum()
    union = np.logical_or(reference_core, rendered_core).sum()
    iou = float(intersection / union * 100) if union else 100.0
    to_reference = distance_transform_edt(~reference_core)
    to_rendered = distance_transform_edt(~rendered_core)
    rendered_distances = to_reference[rendered_core]
    reference_distances = to_rendered[reference_core]
    combined_distances = np.concatenate([rendered_distances, reference_distances])
    amplified = np.clip(delta * 4, 0, 255).astype(np.uint8)
    Image.fromarray(amplified, "RGB").save(diff_path)
    return {
        "mae": mae,
        "rmse": rmse,
        "changed": changed,
        "iou": iou,
        "distance_mean": float(combined_distances.mean()),
        "distance_median": float(np.median(combined_distances)),
        "within_two": float((combined_distances <= 2).mean() * 100),
        "reference_alpha_mae": float(
            np.abs(
                np.asarray(reference.getchannel("A"), dtype=np.float64)
                - np.asarray(rendered.getchannel("A"), dtype=np.float64)
            ).mean()
        ),
    }


def write_side_by_side(reference_path, rendered_path, output_path):
    reference = composite_black(Image.open(reference_path))
    rendered = composite_black(Image.open(rendered_path))
    joined = np.concatenate([reference, rendered], axis=1).astype(np.uint8)
    image = Image.fromarray(joined, "RGB")
    image.resize((768, 384), Image.Resampling.NEAREST).save(output_path)


def run_checks(svg_path, scratch):
    scratch.mkdir(parents=True, exist_ok=True)
    rendered = scratch / "nailara-vector-128.png"
    try:
        import cairosvg

        cairosvg.svg2png(
            url=str(svg_path),
            write_to=str(rendered),
            output_width=128,
            output_height=128,
        )
        renderer = "cairosvg"
    except ImportError:
        rsvg = shutil.which("rsvg-convert")
        if rsvg is None:
            raise RuntimeError("check mode requires cairosvg or rsvg-convert")
        subprocess.run(
            [rsvg, "-w", "128", "-h", "128", "-o", str(rendered), str(svg_path)],
            check=True,
        )
        renderer = "rsvg-convert"
    print(f"renderer {renderer} size 128")
    comparisons = [
        ("nailara.png", ROOT / SOURCE_PATHS[0], scratch / "diff-nailara-128.png"),
        (
            "nailara_logo.trans-dark.png",
            ROOT / SOURCE_PATHS[1],
            scratch / "diff-nailara-trans-dark-128.png",
        ),
    ]
    for name, reference, diff in comparisons:
        metrics = compare(reference, rendered, diff)
        print(
            f"check {name} size 128 mae {metrics['mae']:.6f} "
            f"rmse {metrics['rmse']:.6f} changed {metrics['changed']:.4f}% "
            f"core-iou {metrics['iou']:.4f}% "
            f"core-distance-mean {metrics['distance_mean']:.6f} "
            f"core-distance-median {metrics['distance_median']:.6f} "
            f"core-within-2px {metrics['within_two']:.4f}% "
            f"alpha-mae {metrics['reference_alpha_mae']:.6f}"
        )
        print(f"diff {diff.relative_to(ROOT)}")
    comparison_path = scratch / "compare-v4.png"
    write_side_by_side(ROOT / SOURCE_PATHS[0], rendered, comparison_path)
    print(f"render {rendered.relative_to(ROOT)}")
    print(f"compare {comparison_path.relative_to(ROOT)}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / "data/gfx/logos/vector/nailara.svg",
    )
    parser.add_argument("--config", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument(
        "--scratch", type=Path, default=ROOT / "data/scratchpad/logo-vector"
    )
    args = parser.parse_args()
    output = args.output.resolve()
    config = args.config.resolve() if args.config else output.with_suffix(".cfg")
    output.parent.mkdir(parents=True, exist_ok=True)

    sources = []
    for relative in SOURCE_PATHS:
        path = ROOT / relative
        score, center = load_score(path)
        sources.append({"path": path, "score": score, "center": center})
        print(
            f"source {relative} center {center[0]:.4f},{center[1]:.4f} "
            "arms 8 angle 45.0000"
        )

    silhouette, component_angles = median_silhouette(sources[3]["path"])
    samples = []
    for index in STROKE_SOURCE_INDICES:
        source = sources[index]
        for angle in np.arange(8) * 45:
            north = warp_north(source["score"], source["center"], angle)
            samples.append(aligned_loop(extract_loop(north)))
    loop = np.median(np.stack(samples), axis=0)
    loop = gaussian_filter1d(loop, 0.6, axis=0, mode="wrap")
    primary = np.stack(samples[:24])
    widths = primary[:, :, 0].max(axis=1) - primary[:, :, 0].min(axis=1)
    heights = primary[:, :, 1].max(axis=1) - primary[:, :, 1].min(axis=1)
    scale_x = float(np.median(widths) / np.ptp(loop[:, 0]))
    scale_y = float(np.median(heights) / np.ptp(loop[:, 1]))
    base_y = loop[:, 1].max()
    loop[:, 0] = CENTER + (loop[:, 0] - CENTER) * scale_x
    loop[:, 1] = base_y + (loop[:, 1] - base_y) * scale_y
    polygon = cv2.approxPolyDP(
        loop.astype(np.float32).reshape(-1, 1, 2), POLYGON_TOLERANCE, True
    )[:, 0, :].astype(np.float64)

    silhouette_y, _ = np.where(silhouette > 0)
    tip_radius = float((CENTER - silhouette_y.min()) * 128 / CANONICAL)
    color = line_color()
    output.write_text(build_svg(polygon, tip_radius, color), encoding="utf-8")
    write_config(
        config,
        sources,
        loop,
        polygon,
        samples,
        tip_radius,
        color,
        scale_x,
        scale_y,
    )

    print(f"component angles {','.join(f'{angle:.4f}' for angle in component_angles)}")
    print(f"median closed loops {len(samples)} points {LOOP_POINTS}")
    print(
        f"polygon corners {len(polygon)} tolerance {POLYGON_TOLERANCE:.2f} "
        f"scale {scale_x:.6f},{scale_y:.6f}"
    )
    print(f"arm tip original px {tip_radius:.6f}")
    for index, ratio in enumerate(RING_RATIOS):
        print(f"ring {index} ratio {ratio:.3f} original px {tip_radius * ratio:.6f}")
    print(f"nest scale {NEST_SCALE:.2f} rotate {NEST_ROTATE:.1f} rings 2")
    print(f"line color {color} width {LINE_WIDTH:.6f}")
    print(f"svg {output.relative_to(ROOT)}")
    print(f"cfg {config.relative_to(ROOT)}")
    if args.check:
        run_checks(output, args.scratch.resolve())


if __name__ == "__main__":
    main()

#,,,,,,..,,,.,,,.,,.,,...,,,.,.,,,,.,,,.,,..,,..,,...,...,...,,,,,..,,.,.,,,.,
#D652GM74ONNXIH23OZMMPQQCASX7XBEYOXQQUMYRM7FHU46CHBA6DCNX7ARJAZNUVI5AI66EQSVDW
#\\\|3OJ3JFRVXF3HHUHGISMSVQAYT37VBIGPT32UH7JD4GACD5I6K4B \ / AMOS7 \ YOURUM ::
#\[7]YTMIKJE3WNMSP5MQPW6AWISCC6XGNI356BM2O34P4MBYTSNQ4UDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
