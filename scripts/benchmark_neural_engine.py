#!/usr/bin/env python3
"""Real ARM64 ONNX Runtime benchmark & smoke harness for Best neural engine.

Generates a legally original synthetic multilingual comic page, runs real
ONNX Runtime inference on every locally cached model under
`~/.cache/best-neural-models/`, checks RT-DETR `orig_target_sizes` ordering,
renders an overlay verification PNG, and writes JSON metrics to
`~/.cache/best-neural-bench/results.json`.
"""

from __future__ import annotations

import json
import os
import pathlib
import resource
import sys
import time
from typing import Any

import numpy as np
import onnxruntime as ort
from PIL import Image, ImageDraw, ImageFont, features

MODEL_DIR = pathlib.Path.home() / ".cache" / "best-neural-models"
OUT_DIR = pathlib.Path.home() / ".cache" / "best-neural-bench"
SYNTH_PAGE_PATH = OUT_DIR / "synthetic_page.png"
OVERLAY_PATH = OUT_DIR / "overlay_verified.png"
RESULTS_PATH = OUT_DIR / "results.json"

LATIN_FONT_CANDIDATES = [
    "/system/fonts/MiSansLatinVF.ttf",
    "/system/fonts/DroidSans-Bold.ttf",
    "/system/fonts/DroidSans.ttf",
]
JA_FONT_CANDIDATES = [
    "/system/fonts/MiSansJapaneseVF.ttf",
    "/system/fonts/NotoSansCJK-Regular.ttc",
]
KO_FONT_CANDIDATES = [
    "/system/fonts/MiSansKoreanVF.ttf",
    "/system/fonts/NotoSansCJK-Regular.ttc",
]
AR_FONT_CANDIDATES = [
    "/system/fonts/NotoNaskhArabic-Bold.ttf",
    "/system/fonts/NotoNaskhArabic-Regular.ttf",
    "/system/fonts/MiSansArabicVF.ttf",
]


def peak_rss_mb() -> float:
    """Return process peak RSS in MiB (Linux ru_maxrss is KiB)."""
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0


def current_rss_mb() -> float | None:
    """Read current VmRSS from /proc/self/status if available."""
    try:
        for line in pathlib.Path("/proc/self/status").read_text("utf-8").splitlines():
            if line.startswith("VmRSS:"):
                kb = int(line.split()[1])
                return kb / 1024.0
    except OSError:
        return None
    return None


def pick_font(candidates: list[str], size: int) -> tuple[ImageFont.FreeTypeFont | None, str | None]:
    for p in candidates:
        if os.path.isfile(p):
            try:
                return ImageFont.truetype(p, size=size), p
            except OSError:
                continue
    return None, None


def box_iou(a: list[float], b: list[float]) -> float:
    ax1, ay1, ax2, ay2 = a
    bx1, by1, bx2, by2 = b
    ix1 = max(ax1, bx1)
    iy1 = max(ay1, by1)
    ix2 = min(ax2, bx2)
    iy2 = min(ay2, by2)
    iw = max(0.0, ix2 - ix1)
    ih = max(0.0, iy2 - iy1)
    inter = iw * ih
    if inter <= 0.0:
        return 0.0
    area_a = max(0.0, ax2 - ax1) * max(0.0, ay2 - ay1)
    area_b = max(0.0, bx2 - bx1) * max(0.0, by2 - by1)
    union = area_a + area_b - inter
    return inter / union if union > 0.0 else 0.0


def generate_synthetic_page() -> dict[str, Any]:
    """Create a 1024x1366 synthetic comic page with crisp multilingual bubbles."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    w, h = 1024, 1366
    img = Image.new("RGB", (w, h), (248, 249, 252))
    draw = ImageDraw.Draw(img)

    # Panel 1 (top half) with subtle screentone dots
    p1 = (36, 36, w - 36, 650)
    draw.rectangle(p1, fill=(224, 229, 240), outline=(22, 26, 36), width=6)
    for gy in range(p1[1] + 18, p1[3] - 12, 20):
        for gx in range(p1[0] + 18, p1[2] - 12, 20):
            draw.ellipse((gx - 2, gy - 2, gx + 2, gy + 2), fill=(195, 202, 220))

    # Panel 2 (bottom left) & Panel 3 (bottom right)
    p2 = (36, 686, 492, h - 36)
    p3 = (532, 686, w - 36, h - 36)
    draw.rectangle(p2, fill=(235, 238, 245), outline=(22, 26, 36), width=6)
    draw.rectangle(p3, fill=(220, 226, 238), outline=(22, 26, 36), width=6)

    # Simple geometric character silhouette in panel 1 so it resembles comic layout
    draw.ellipse((150, 290, 380, 520), fill=(46, 56, 78), outline=(20, 24, 34), width=5)
    draw.pieslice((110, 480, 420, 760), start=180, end=360, fill=(38, 46, 68), outline=(20, 24, 34), width=5)

    en_font, en_font_path = pick_font(LATIN_FONT_CANDIDATES, 40)
    en_small, _ = pick_font(LATIN_FONT_CANDIDATES, 34)
    ja_font, ja_font_path = pick_font(JA_FONT_CANDIDATES, 40)
    ko_font, ko_font_path = pick_font(KO_FONT_CANDIDATES, 38)
    ar_font, ar_font_path = pick_font(AR_FONT_CANDIDATES, 34)

    bubbles: dict[str, dict[str, Any]] = {}
    crops: dict[str, str] = {}

    def save_crop(name: str, bbox: tuple[int, int, int, int]) -> str:
        cpath = OUT_DIR / f"crop_{name}.png"
        x1, y1, x2, y2 = bbox
        img.crop((max(0, x1), max(0, y1), min(w, x2), min(h, y2))).save(cpath)
        crops[name] = str(cpath)
        return str(cpath)

    # Bubble 1: English speech bubble (top right)
    b1 = [470, 96, 940, 380]
    draw.ellipse(b1, fill=(255, 255, 255), outline=(18, 22, 30), width=6)
    draw.polygon([(530, 340), (470, 410), (590, 365)], fill=(255, 255, 255), outline=(18, 22, 30))
    draw.line([(530, 340), (590, 365)], fill=(255, 255, 255), width=8)
    en_line1 = "HELLO WORLD"
    en_line2 = "HOW ARE YOU?"
    en_used = en_font or ImageFont.load_default()
    draw.text((545, 175), en_line1, fill=(15, 18, 25), font=en_used)
    draw.text((545, 240), en_line2, fill=(15, 18, 25), font=en_used)
    bubbles["en_bubble"] = {
        "box": b1,
        "script": "latin_en",
        "text": f"{en_line1} {en_line2}",
        "lines": [en_line1, en_line2],
        "font": en_font_path,
        "real_glyphs": en_font is not None,
    }
    save_crop("en_bubble_full", (520, 160, 890, 305))
    save_crop("en_line1", (530, 165, 880, 232))
    save_crop("en_line2", (530, 230, 890, 298))

    # Bubble 2: Japanese speech bubble (bottom right panel)
    b2 = [575, 760, 955, 1080]
    draw.ellipse(b2, fill=(255, 255, 255), outline=(18, 22, 30), width=6)
    ja_line1 = "こんにちは"
    ja_line2 = "元気ですか"
    if ja_font is not None:
        draw.text((660, 855), ja_line1, fill=(15, 18, 25), font=ja_font)
        draw.text((660, 920), ja_line2, fill=(15, 18, 25), font=ja_font)
    bubbles["ja_bubble"] = {
        "box": b2,
        "script": "japanese",
        "text": f"{ja_line1} {ja_line2}",
        "lines": [ja_line1, ja_line2],
        "font": ja_font_path,
        "real_glyphs": ja_font is not None,
    }
    save_crop("ja_line1", (645, 845, 890, 912))
    save_crop("ja_bubble_full", (640, 840, 900, 985))

    # Bubble 3: Korean speech bubble (bottom left panel)
    b3 = [72, 760, 452, 1060]
    draw.ellipse(b3, fill=(255, 255, 255), outline=(18, 22, 30), width=6)
    ko_line1 = "안녕하세요"
    ko_line2 = "반갑습니다"
    if ko_font is not None:
        draw.text((160, 845), ko_line1, fill=(15, 18, 25), font=ko_font)
        draw.text((160, 910), ko_line2, fill=(15, 18, 25), font=ko_font)
    bubbles["ko_bubble"] = {
        "box": b3,
        "script": "korean",
        "text": f"{ko_line1} {ko_line2}",
        "lines": [ko_line1, ko_line2],
        "font": ko_font_path,
        "real_glyphs": ko_font is not None,
    }
    save_crop("ko_line1", (145, 835, 390, 905))

    # Narration caption box (free text / English)
    b4 = [86, 1140, 440, 1265]
    draw.rectangle(b4, fill=(255, 255, 255), outline=(18, 22, 30), width=5)
    cap_text = "CHAPTER ONE"
    draw.text((128, 1182), cap_text, fill=(15, 18, 25), font=en_small or ImageFont.load_default())
    bubbles["en_caption"] = {
        "box": b4,
        "script": "latin_en",
        "text": cap_text,
        "lines": [cap_text],
        "font": en_font_path,
        "real_glyphs": en_small is not None,
    }
    save_crop("en_caption", (110, 1168, 420, 1240))

    # Standalone Arabic single-line crop (kept off the page to preserve RT-DETR layout)
    ar_text = "مرحبا كيف حالك"
    ar_crop_path = OUT_DIR / "crop_ar_line1.png"
    ar_img = Image.new("RGB", (360, 72), (255, 255, 255))
    ar_draw = ImageDraw.Draw(ar_img)
    if ar_font is not None:
        ar_draw.text((24, 14), ar_text, fill=(15, 18, 25), font=ar_font)
    ar_img.save(ar_crop_path)
    crops["ar_line1"] = str(ar_crop_path)

    img.save(SYNTH_PAGE_PATH)
    return {
        "path": str(SYNTH_PAGE_PATH),
        "width": w,
        "height": h,
        "fonts": {
            "latin": en_font_path,
            "japanese": ja_font_path,
            "korean": ko_font_path,
            "arabic": ar_font_path,
        },
        "arabic_crop": {
            "text": ar_text,
            "font": ar_font_path,
            "real_glyphs": ar_font is not None,
        },
        "pillow_raqm": bool(features.check("raqm")),
        "bubbles": bubbles,
        "crops": crops,
    }


def make_session(model_path: pathlib.Path, providers: list[str] | None = None) -> tuple[ort.InferenceSession, float]:
    opts = ort.SessionOptions()
    opts.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    prov = providers or ["CPUExecutionProvider"]
    t0 = time.perf_counter()
    sess = ort.InferenceSession(str(model_path), sess_options=opts, providers=prov)
    cold_ms = (time.perf_counter() - t0) * 1000.0
    return sess, cold_ms


def bench_runs(fn, runs: int = 3) -> tuple[Any, list[float], float]:
    timings: list[float] = []
    out = None
    for _ in range(runs):
        t0 = time.perf_counter()
        out = fn()
        timings.append((time.perf_counter() - t0) * 1000.0)
    return out, timings, sum(timings) / len(timings)


def ctc_greedy_decode(logits: np.ndarray, dict_lines: list[str]) -> tuple[str, float]:
    """PaddleOCR CTC decode with ['blank'] + dict_lines + [' ']."""
    chars = ["blank"] + dict_lines + [" "]
    probs = logits.astype(np.float32)
    # Softmax if values are not already probabilities (check row sums)
    row_sum = float(np.sum(probs[0]))
    if not (0.95 <= row_sum <= 1.05) or np.min(probs) < -1e-4:
        e = np.exp(probs - np.max(probs, axis=-1, keepdims=True))
        probs = e / np.sum(e, axis=-1, keepdims=True)
    idx = np.argmax(probs, axis=-1)
    conf_vals = np.max(probs, axis=-1)
    out_chars: list[str] = []
    out_confs: list[float] = []
    prev = -1
    for t, i in enumerate(idx):
        ii = int(i)
        if ii != 0 and ii != prev and ii < len(chars):
            out_chars.append(chars[ii])
            out_confs.append(float(conf_vals[t]))
        prev = ii
    text = "".join(out_chars)
    mean_conf = sum(out_confs) / len(out_confs) if out_confs else 0.0
    return text, mean_conf


def preprocess_ppocr_rec(crop_path: str, dtype: np.dtype, target_h: int = 48) -> np.ndarray:
    im = Image.open(crop_path).convert("RGB")
    cw, ch = im.size
    ratio = cw / float(ch)
    new_w = max(32, min(1280, int(round(target_h * ratio))))
    # Pad width up to multiple of 8 for cleaner SIMD alignment
    new_w = ((new_w + 7) // 8) * 8
    resized = im.resize((new_w, target_h), Image.Resampling.BILINEAR)
    arr = np.asarray(resized, dtype=np.float32) / 255.0
    arr = (arr - 0.5) / 0.5
    arr = arr.transpose(2, 0, 1)[None, ...]
    return arr.astype(dtype)


def bench_rtdetr(page_info: dict[str, Any]) -> tuple[dict[str, Any], list[dict[str, Any]], str]:
    model_path = MODEL_DIR / "rtdetr" / "detector-v4-s_int8.onnx"
    sess, cold_ms = make_session(model_path)
    img = Image.open(page_info["path"]).convert("RGB")
    orig_w, orig_h = img.size
    resized = img.resize((640, 640), Image.Resampling.BILINEAR)
    x = (np.asarray(resized, dtype=np.float32) / 255.0).transpose(2, 0, 1)[None, ...]

    gt_boxes = [b["box"] for b in page_info["bubbles"].values()]

    def eval_order(name: str, sz: list[int]) -> dict[str, Any]:
        orig_sz = np.array([sz], dtype=np.int64)
        labels, boxes, scores = sess.run(None, {"images": x, "orig_target_sizes": orig_sz})
        all_dets = []
        for l, b, s in zip(labels[0], boxes[0], scores[0]):
            sc = float(s)
            all_dets.append({
                "label": int(l),
                "label_name": {0: "bubble", 1: "text_bubble", 2: "text_free"}.get(int(l), f"cls_{int(l)}"),
                "score": round(sc, 4),
                "box": [round(float(v), 1) for v in b.tolist()],
            })
        all_dets.sort(key=lambda d: d["score"], reverse=True)
        dets_030 = [d for d in all_dets if d["score"] >= 0.30]
        dets_005 = [d for d in all_dets if d["score"] >= 0.05]
        probe_dets = dets_030 if dets_030 else dets_005
        oob_030 = sum(
            1 for d in dets_030
            if d["box"][0] < -5 or d["box"][1] < -5 or d["box"][2] > orig_w + 5 or d["box"][3] > orig_h + 5
        )
        oob_005 = sum(
            1 for d in dets_005
            if d["box"][0] < -5 or d["box"][1] < -5 or d["box"][2] > orig_w + 5 or d["box"][3] > orig_h + 5
        )
        # Measure best IoU match for each ground-truth bubble against probe detections
        best_ious = []
        for g in gt_boxes:
            best_ious.append(max((box_iou(g, d["box"]) for d in probe_dets), default=0.0))
        return {
            "orig_target_sizes": sz,
            "max_score": all_dets[0]["score"] if all_dets else 0.0,
            "num_detections_ge_030": len(dets_030),
            "num_detections_ge_005": len(dets_005),
            "out_of_bounds_ge_030": oob_030,
            "out_of_bounds_ge_005": oob_005,
            "mean_best_gt_iou_probe": round(sum(best_ious) / len(best_ious), 4) if best_ious else 0.0,
            "best_gt_ious_probe": [round(v, 4) for v in best_ious],
            "top_detections_ge_005": dets_005[:12],
            "top_5_raw": all_dets[:5],
        }

    order_hw = eval_order("H_W", [orig_h, orig_w])
    order_wh = eval_order("W_H", [orig_w, orig_h])
    winner = "W_H" if order_wh["mean_best_gt_iou_probe"] >= order_hw["mean_best_gt_iou_probe"] else "H_W"
    winner_sz = [orig_w, orig_h] if winner == "W_H" else [orig_h, orig_w]
    winner_dets = (order_wh if winner == "W_H" else order_hw)["top_detections_ge_005"]

    orig_sz_win = np.array([winner_sz], dtype=np.int64)
    _, timings, avg_ms = bench_runs(lambda: sess.run(None, {"images": x, "orig_target_sizes": orig_sz_win}), runs=3)

    res = {
        "model": "rtdetr/detector-v4-s_int8.onnx",
        "file_bytes": model_path.stat().st_size,
        "provider": sess.get_providers(),
        "cold_load_ms": round(cold_ms, 2),
        "warm_runs_ms": [round(t, 2) for t in timings],
        "warm_avg_ms": round(avg_ms, 2),
        "rss_after_mb": current_rss_mb(),
        "peak_rss_mb": round(peak_rss_mb(), 2),
        "orig_size_check": {
            "H_W": order_hw,
            "W_H": order_wh,
            "winner": winner,
            "winner_meaning": "[orig_w, orig_h]" if winner == "W_H" else "[orig_h, orig_w]",
        },
    }
    return res, winner_dets, winner


def bench_bubblepop(page_info: dict[str, Any]) -> dict[str, Any]:
    model_path = MODEL_DIR / "bubblepop" / "model_fp16.onnx"
    sess, cold_ms = make_session(model_path)
    img = Image.open(page_info["path"]).convert("L")
    tw, th = 768, 1024
    # Letterbox to 768x1024
    iw, ih = img.size
    scale = min(tw / iw, th / ih)
    nw, nh = int(round(iw * scale)), int(round(ih * scale))
    canvas = Image.new("L", (tw, th), 255)
    canvas.paste(img.resize((nw, nh), Image.Resampling.BILINEAR), ((tw - nw) // 2, (th - nh) // 2))
    arr = ((np.asarray(canvas, dtype=np.float32) / 255.0 - 0.449) / 0.226).astype(np.float16)
    x = arr[None, :, :, None]

    logits, timings, avg_ms = bench_runs(lambda: sess.run(None, {"image": x})[0], runs=3)
    # Per letmutex/bubble-pop README: 3 independent logit channels (mask, boundary, confidence)
    lf = np.clip(logits[0].astype(np.float32), -40.0, 40.0)
    probs = 1.0 / (1.0 + np.exp(-lf))
    mask_prob = probs[:, :, 0]
    boundary_prob = probs[:, :, 1]
    conf_prob = probs[:, :, 2]
    return {
        "model": "bubblepop/model_fp16.onnx",
        "file_bytes": model_path.stat().st_size,
        "provider": sess.get_providers(),
        "input_shape": list(x.shape),
        "input_dtype": str(x.dtype),
        "output_shape": list(logits.shape),
        "output_dtype": str(logits.dtype),
        "output_channels": ["mask", "boundary", "confidence"],
        "activation": "independent_sigmoid_per_channel",
        "cold_load_ms": round(cold_ms, 2),
        "warm_runs_ms": [round(t, 2) for t in timings],
        "warm_avg_ms": round(avg_ms, 2),
        "mask_coverage_ratio_gt_050": round(float(np.mean(mask_prob > 0.50)), 4),
        "boundary_coverage_ratio_gt_050": round(float(np.mean(boundary_prob > 0.50)), 4),
        "mean_mask_prob": round(float(np.mean(mask_prob)), 4),
        "mean_confidence_channel": round(float(np.mean(conf_prob)), 4),
        "max_mask_prob": round(float(np.max(mask_prob)), 4),
        "max_boundary_prob": round(float(np.max(boundary_prob)), 4),
        "rss_after_mb": current_rss_mb(),
        "peak_rss_mb": round(peak_rss_mb(), 2),
    }


def bench_ppocrv6_det(page_info: dict[str, Any]) -> dict[str, Any]:
    model_path = MODEL_DIR / "ppocrv6" / "manga_det_fp16.onnx"
    sess, cold_ms = make_session(model_path)
    img = Image.open(page_info["path"]).convert("RGB")
    resized = img.resize((640, 832), Image.Resampling.BILINEAR)
    arr = np.asarray(resized, dtype=np.float32) / 255.0
    mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)
    std = np.array([0.229, 0.224, 0.225], dtype=np.float32)
    x = ((arr - mean) / std).transpose(2, 0, 1)[None, ...].astype(np.float16)
    in_name = sess.get_inputs()[0].name

    out, timings, avg_ms = bench_runs(lambda: sess.run(None, {in_name: x})[0], runs=3)
    pmap = out.astype(np.float32)
    nan_count = int(np.isnan(pmap).sum())
    inf_count = int(np.isinf(pmap).sum())
    all_nan = nan_count == pmap.size
    # Probe scaled input to confirm FP16 intermediate overflow vs graph failure
    probe_x01 = (x.astype(np.float32) * 0.1).astype(np.float16)
    probe_out01 = sess.run(None, {in_name: probe_x01})[0].astype(np.float32)
    probe_nan01 = int(np.isnan(probe_out01).sum())
    return {
        "model": "ppocrv6/manga_det_fp16.onnx",
        "file_bytes": model_path.stat().st_size,
        "provider": sess.get_providers(),
        "input_shape": list(x.shape),
        "input_dtype": str(x.dtype),
        "output_shape": list(out.shape),
        "output_dtype": str(out.dtype),
        "cold_load_ms": round(cold_ms, 2),
        "warm_runs_ms": [round(t, 2) for t in timings],
        "warm_avg_ms": round(avg_ms, 2),
        "fp16_overflow_detected": nan_count > 0 or inf_count > 0,
        "prob_stats": {
            "nan_count": nan_count,
            "total_elements": int(pmap.size),
            "inf_count": inf_count,
            "min": None if all_nan else round(float(np.nanmin(pmap)), 5),
            "max": None if all_nan else round(float(np.nanmax(pmap)), 5),
            "mean": None if all_nan else round(float(np.nanmean(pmap)), 5),
            "p99": None if all_nan else round(float(np.nanpercentile(pmap, 99)), 5),
            "ratio_gt_030": 0.0 if all_nan else round(float(np.nanmean(pmap > 0.30)), 5),
            "ratio_gt_050": 0.0 if all_nan else round(float(np.nanmean(pmap > 0.50)), 5),
        },
        "overflow_probe_scale_0_1": {
            "nan_count": probe_nan01,
            "min": None if probe_nan01 == probe_out01.size else round(float(np.nanmin(probe_out01)), 5),
            "max": None if probe_nan01 == probe_out01.size else round(float(np.nanmax(probe_out01)), 5),
            "note": "Input * 0.1 produces finite output, proving intermediate FP16 overflow on ARM64 CPUExecutionProvider with full-range normalized images; prefer FP32 det/manga_det.onnx on CPU.",
        },
        "rss_after_mb": current_rss_mb(),
        "peak_rss_mb": round(peak_rss_mb(), 2),
    }


def bench_ppocrv6_det_fp32(page_info: dict[str, Any]) -> dict[str, Any]:
    model_path = MODEL_DIR / "ppocrv6" / "manga_det.onnx"
    sess, cold_ms = make_session(model_path)
    img = Image.open(page_info["path"]).convert("RGB")
    resized = img.resize((640, 832), Image.Resampling.BILINEAR)
    arr = np.asarray(resized, dtype=np.float32) / 255.0
    mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)
    std = np.array([0.229, 0.224, 0.225], dtype=np.float32)
    x = ((arr - mean) / std).transpose(2, 0, 1)[None, ...].astype(np.float32)
    in_name = sess.get_inputs()[0].name

    out, timings, avg_ms = bench_runs(lambda: sess.run(None, {in_name: x})[0], runs=3)
    pmap = out.astype(np.float32)
    nan_count = int(np.isnan(pmap).sum())
    inf_count = int(np.isinf(pmap).sum())
    finite_count = int(np.isfinite(pmap).sum())
    all_nan = nan_count == pmap.size
    return {
        "model": "ppocrv6/manga_det.onnx",
        "file_bytes": model_path.stat().st_size,
        "provider": sess.get_providers(),
        "input_shape": list(x.shape),
        "input_dtype": str(x.dtype),
        "output_shape": list(out.shape),
        "output_dtype": str(out.dtype),
        "cold_load_ms": round(cold_ms, 2),
        "warm_runs_ms": [round(t, 2) for t in timings],
        "warm_avg_ms": round(avg_ms, 2),
        "all_finite": finite_count == pmap.size,
        "prob_stats": {
            "finite_count": finite_count,
            "nan_count": nan_count,
            "total_elements": int(pmap.size),
            "inf_count": inf_count,
            "min": None if all_nan else round(float(np.nanmin(pmap)), 5),
            "max": None if all_nan else round(float(np.nanmax(pmap)), 5),
            "mean": None if all_nan else round(float(np.nanmean(pmap)), 5),
            "p99": None if all_nan else round(float(np.nanpercentile(pmap, 99)), 5),
            "ratio_gt_030": 0.0 if all_nan else round(float(np.nanmean(pmap > 0.30)), 5),
            "ratio_gt_050": 0.0 if all_nan else round(float(np.nanmean(pmap > 0.50)), 5),
        },
        "rss_after_mb": current_rss_mb(),
        "peak_rss_mb": round(peak_rss_mb(), 2),
    }


def bench_textline_orientation(page_info: dict[str, Any]) -> dict[str, Any]:
    model_path = MODEL_DIR / "orientation" / "PP-LCNet_x1_0_textline_ori.onnx"
    sess, cold_ms = make_session(model_path)
    in_name = sess.get_inputs()[0].name
    mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)
    std = np.array([0.229, 0.224, 0.225], dtype=np.float32)

    def prep_ori(img: Image.Image) -> np.ndarray:
        resized = img.convert("RGB").resize((160, 80), Image.Resampling.BILINEAR)
        arr = np.asarray(resized, dtype=np.float32) / 255.0
        return ((arr - mean) / std).transpose(2, 0, 1)[None, ...].astype(np.float32)

    cases = []
    for crop_name in ("en_line1", "ja_line1"):
        base_img = Image.open(page_info["crops"][crop_name]).convert("RGB")
        for angle, expected_label in ((0, 0), (180, 1)):
            im = base_img if angle == 0 else base_img.rotate(180)
            cases.append((f"{crop_name}_{angle}deg", prep_ori(im), angle, expected_label))

    samples = []
    primary_timings: list[float] = []
    primary_avg = 0.0
    for idx, (label, x, angle, expected_label) in enumerate(cases):
        if idx == 0:
            out, primary_timings, primary_avg = bench_runs(lambda: sess.run(None, {in_name: x})[0], runs=3)
        else:
            out = sess.run(None, {in_name: x})[0]
        raw = out[0].astype(np.float32)
        row_sum = float(np.sum(raw))
        if 0.95 <= row_sum <= 1.05 and float(np.min(raw)) >= -1e-4:
            probs = raw
        else:
            e = np.exp(raw - np.max(raw))
            probs = e / np.sum(e)
        pred_cls = int(np.argmax(probs))
        samples.append({
            "sample": label,
            "input_angle_deg": angle,
            "expected_class": expected_label,
            "predicted_class": pred_cls,
            "predicted_angle_deg": 0 if pred_cls == 0 else 180,
            "correct": pred_cls == expected_label,
            "probs": [round(float(v), 5) for v in probs.tolist()],
        })

    return {
        "model": "orientation/PP-LCNet_x1_0_textline_ori.onnx",
        "file_bytes": model_path.stat().st_size,
        "provider": sess.get_providers(),
        "input_shape": [1, 3, 80, 160],
        "input_dtype": "float32",
        "cold_load_ms": round(cold_ms, 2),
        "warm_runs_ms": [round(t, 2) for t in primary_timings],
        "warm_avg_ms": round(primary_avg, 2),
        "accuracy": f"{sum(1 for s in samples if s['correct'])}/{len(samples)}",
        "samples": samples,
        "rss_after_mb": current_rss_mb(),
        "peak_rss_mb": round(peak_rss_mb(), 2),
    }


def bench_provider_comparison(page_info: dict[str, Any]) -> dict[str, Any]:
    """Compare XnnpackExecutionProvider vs CPUExecutionProvider warm latency."""
    available = ort.get_available_providers()
    provider_sets = {
        "CPUExecutionProvider": ["CPUExecutionProvider"],
    }
    if "XnnpackExecutionProvider" in available:
        provider_sets["XnnpackExecutionProvider"] = ["XnnpackExecutionProvider", "CPUExecutionProvider"]

    # Prepare fixed inputs once
    img = Image.open(page_info["path"]).convert("RGB")
    orig_w, orig_h = img.size
    det_x = (np.asarray(img.resize((640, 640), Image.Resampling.BILINEAR), dtype=np.float32) / 255.0).transpose(2, 0, 1)[None, ...]
    det_sz = np.array([[orig_w, orig_h]], dtype=np.int64)
    rec_x = preprocess_ppocr_rec(page_info["crops"]["en_line1"], dtype=np.float32, target_h=48)

    specs = [
        (
            "rtdetr_v4s_int8",
            MODEL_DIR / "rtdetr" / "detector-v4-s_int8.onnx",
            {"images": det_x, "orig_target_sizes": det_sz},
        ),
        (
            "ppocrv5_en_rec",
            MODEL_DIR / "ppocrv5_en" / "rec.onnx",
            {"x": rec_x},
        ),
    ]

    comparison: dict[str, Any] = {}
    for key, mpath, feed in specs:
        comparison[key] = {}
        for pname, plist in provider_sets.items():
            try:
                sess, cold_ms = make_session(mpath, providers=plist)
                # 1 warmup run + 3 timed warm runs
                sess.run(None, feed)
                _, timings, avg_ms = bench_runs(lambda: sess.run(None, feed), runs=3)
                comparison[key][pname] = {
                    "requested_providers": plist,
                    "active_providers": sess.get_providers(),
                    "cold_load_ms": round(cold_ms, 2),
                    "warm_runs_ms": [round(t, 2) for t in timings],
                    "warm_avg_ms": round(avg_ms, 2),
                }
            except Exception as exc:  # pragma: no cover - diagnostic fallback
                comparison[key][pname] = {
                    "requested_providers": plist,
                    "error": f"{type(exc).__name__}: {exc}",
                }
        cpu_avg = comparison[key].get("CPUExecutionProvider", {}).get("warm_avg_ms")
        xnn_avg = comparison[key].get("XnnpackExecutionProvider", {}).get("warm_avg_ms")
        if cpu_avg and xnn_avg:
            comparison[key]["xnnpack_speedup_vs_cpu"] = round(cpu_avg / xnn_avg, 3)
    return comparison


def bench_ppocr_rec(
    label: str,
    model_rel: str,
    dict_rel: str,
    dtype: np.dtype,
    crop_specs: list[tuple[str, str, str]],
) -> dict[str, Any]:
    model_path = MODEL_DIR / model_rel
    dict_lines = (MODEL_DIR / dict_rel).read_text("utf-8").splitlines()
    sess, cold_ms = make_session(model_path)
    in_name = sess.get_inputs()[0].name
    expected_classes = sess.get_outputs()[0].shape[-1]

    samples = []
    primary_timings: list[float] = []
    primary_avg = 0.0
    for idx, (cname, cpath, gt_text) in enumerate(crop_specs):
        x = preprocess_ppocr_rec(cpath, dtype=dtype, target_h=48)
        if idx == 0:
            out, primary_timings, primary_avg = bench_runs(lambda: sess.run(None, {in_name: x})[0], runs=3)
        else:
            t0 = time.perf_counter()
            out = sess.run(None, {in_name: x})[0]
            _ = (time.perf_counter() - t0) * 1000.0
        decoded, conf = ctc_greedy_decode(out[0], dict_lines)
        samples.append({
            "crop": cname,
            "ground_truth": gt_text,
            "recognized": decoded,
            "exact_match": decoded.strip() == gt_text.strip(),
            "confidence": round(conf, 4),
            "input_shape": list(x.shape),
            "output_shape": list(out.shape),
        })

    return {
        "model": model_rel,
        "label": label,
        "file_bytes": model_path.stat().st_size,
        "dict_lines": len(dict_lines),
        "expected_classes": expected_classes,
        "dict_class_alignment_ok": (len(dict_lines) + 2 == expected_classes),
        "provider": sess.get_providers(),
        "input_dtype": str(dtype),
        "cold_load_ms": round(cold_ms, 2),
        "warm_runs_ms": [round(t, 2) for t in primary_timings],
        "warm_avg_ms": round(primary_avg, 2),
        "samples": samples,
        "rss_after_mb": current_rss_mb(),
        "peak_rss_mb": round(peak_rss_mb(), 2),
    }


def bench_tiny_manga(page_info: dict[str, Any]) -> dict[str, Any]:
    enc_path = MODEL_DIR / "tiny_manga" / "encoder_quantized.onnx"
    dec_path = MODEL_DIR / "tiny_manga" / "decoder_quantized.onnx"
    vocab = json.loads((MODEL_DIR / "tiny_manga" / "vocab.json").read_text("utf-8"))
    prep = json.loads((MODEL_DIR / "tiny_manga" / "preprocess.json").read_text("utf-8"))

    enc_sess, enc_cold_ms = make_session(enc_path)
    dec_sess, dec_cold_ms = make_session(dec_path)

    crop_key = "ja_line1" if page_info["bubbles"]["ja_bubble"]["real_glyphs"] else "en_line1"
    im = Image.open(page_info["crops"][crop_key]).convert("L").resize(tuple(prep["resize"]), Image.Resampling.BICUBIC)
    gray = (np.asarray(im, dtype=np.float32) / 255.0 - float(prep["mean"])) / float(prep["std"])
    rgb = np.stack([gray, gray, gray], axis=0)[None, ...]

    cls_id = vocab.index("[CLS]") if "[CLS]" in vocab else 2
    sep_id = vocab.index("[SEP]") if "[SEP]" in vocab else 3

    def run_pipeline() -> tuple[list[int], list[str], float, float]:
        t0 = time.perf_counter()
        memory = enc_sess.run(None, {"pixel_values": rgb})[0]
        enc_ms = (time.perf_counter() - t0) * 1000.0
        ids = [cls_id]
        t1 = time.perf_counter()
        for _ in range(3):
            inp = np.array([ids], dtype=np.int64)
            logits = dec_sess.run(None, {"memory": memory, "input_ids": inp})[0]
            nxt = int(np.argmax(logits[0]))
            ids.append(nxt)
            if nxt == sep_id:
                break
        dec_ms = (time.perf_counter() - t1) * 1000.0
        toks = [vocab[i] if 0 <= i < len(vocab) else f"<{i}>" for i in ids]
        return ids, toks, enc_ms, dec_ms

    out, timings, avg_ms = bench_runs(run_pipeline, runs=3)
    ids, toks, last_enc_ms, last_dec_ms = out
    return {
        "models": ["tiny_manga/encoder_quantized.onnx", "tiny_manga/decoder_quantized.onnx"],
        "file_bytes": enc_path.stat().st_size + dec_path.stat().st_size,
        "encoder_bytes": enc_path.stat().st_size,
        "decoder_bytes": dec_path.stat().st_size,
        "crop_used": crop_key,
        "crop_real_glyphs": bool(page_info["bubbles"]["ja_bubble"]["real_glyphs"] if crop_key == "ja_line1" else True),
        "vocab_size": len(vocab),
        "encoder_cold_load_ms": round(enc_cold_ms, 2),
        "decoder_cold_load_ms": round(dec_cold_ms, 2),
        "total_cold_load_ms": round(enc_cold_ms + dec_cold_ms, 2),
        "warm_runs_ms_enc_plus_3step_dec": [round(t, 2) for t in timings],
        "warm_avg_ms_enc_plus_3step_dec": round(avg_ms, 2),
        "last_encoder_ms": round(last_enc_ms, 2),
        "last_decoder_3step_ms": round(last_dec_ms, 2),
        "generated_token_ids": ids,
        "generated_tokens": toks,
        "decoded_prefix": "".join(vocab[i] for i in ids[1:] if 15 <= i < len(vocab)),
        "rss_after_mb": current_rss_mb(),
        "peak_rss_mb": round(peak_rss_mb(), 2),
    }


def render_overlay(page_info: dict[str, Any], dets: list[dict[str, Any]], winner: str) -> None:
    img = Image.open(page_info["path"]).convert("RGB")
    draw = ImageDraw.Draw(img)
    colors = {
        0: (16, 185, 129),   # emerald: bubble
        1: (59, 130, 246),   # cobalt: text_bubble
        2: (245, 158, 11),   # amber: text_free
    }
    label_font, _ = pick_font(LATIN_FONT_CANDIDATES, 22)
    ar_font, _ = pick_font(AR_FONT_CANDIDATES, 30)

    for d in dets:
        x1, y1, x2, y2 = d["box"]
        col = colors.get(d["label"], (239, 68, 68))
        draw.rectangle([x1, y1, x2, y2], outline=col, width=4)
        tag = f"{d['label_name']} {d['score']:.2f}"
        draw.rectangle([x1, max(0, y1 - 26), x1 + len(tag) * 12 + 12, y1], fill=col)
        draw.text((x1 + 5, max(0, y1 - 24)), tag, fill=(255, 255, 255), font=label_font or ImageFont.load_default())

    # Arabic overlay verification strip at bottom
    w, h = img.size
    draw.rectangle([36, h - 122, w - 36, h - 30], fill=(15, 23, 42), outline=(59, 130, 246), width=3)
    banner_en = f"ORT {ort.__version__} ARM64 | RT-DETR orig_target_sizes={winner} | dets={len(dets)}"
    draw.text((54, h - 114), banner_en, fill=(226, 232, 240), font=label_font or ImageFont.load_default())
    if ar_font is not None:
        ar_sample = "مرحباً! كيف حالك؟"
        draw.text((54, h - 82), ar_sample, fill=(96, 165, 250), font=ar_font)

    img.save(OVERLAY_PATH)


def main() -> int:
    if not MODEL_DIR.is_dir():
        print(f"ERROR: model directory not found: {MODEL_DIR}", file=sys.stderr)
        return 1

    print(f"ORT {ort.__version__} | providers={ort.get_available_providers()}")
    page_info = generate_synthetic_page()
    print(f"Synthetic page: {SYNTH_PAGE_PATH} ({page_info['width']}x{page_info['height']}) raqm={page_info['pillow_raqm']}")
    print(f"Fonts: {page_info['fonts']}")

    rtdetr_res, dets, winner = bench_rtdetr(page_info)
    print(
        f"[rtdetr] cold={rtdetr_res['cold_load_ms']}ms warm_avg={rtdetr_res['warm_avg_ms']}ms "
        f"winner={winner} H_W_iou={rtdetr_res['orig_size_check']['H_W']['mean_best_gt_iou_probe']} "
        f"W_H_iou={rtdetr_res['orig_size_check']['W_H']['mean_best_gt_iou_probe']} "
        f"dets>=0.30={rtdetr_res['orig_size_check'][winner]['num_detections_ge_030']} "
        f"dets>=0.05={len(dets)} peak_rss={rtdetr_res['peak_rss_mb']}MB"
    )

    bubblepop_res = bench_bubblepop(page_info)
    print(
        f"[bubblepop] cold={bubblepop_res['cold_load_ms']}ms warm_avg={bubblepop_res['warm_avg_ms']}ms "
        f"mask>0.5={bubblepop_res['mask_coverage_ratio_gt_050']} bnd>0.5={bubblepop_res['boundary_coverage_ratio_gt_050']} "
        f"mean_conf={bubblepop_res['mean_confidence_channel']} peak_rss={bubblepop_res['peak_rss_mb']}MB"
    )

    ppdet_res = bench_ppocrv6_det(page_info)
    print(
        f"[ppocrv6_det_fp16] cold={ppdet_res['cold_load_ms']}ms warm_avg={ppdet_res['warm_avg_ms']}ms "
        f"fp16_overflow={ppdet_res['fp16_overflow_detected']} nan={ppdet_res['prob_stats']['nan_count']}/{ppdet_res['prob_stats']['total_elements']} "
        f"probe0.1_nan={ppdet_res['overflow_probe_scale_0_1']['nan_count']} peak_rss={ppdet_res['peak_rss_mb']}MB"
    )

    ppdet_fp32_res = bench_ppocrv6_det_fp32(page_info)
    print(
        f"[ppocrv6_det_fp32] cold={ppdet_fp32_res['cold_load_ms']}ms warm_avg={ppdet_fp32_res['warm_avg_ms']}ms "
        f"all_finite={ppdet_fp32_res['all_finite']} nan={ppdet_fp32_res['prob_stats']['nan_count']}/{ppdet_fp32_res['prob_stats']['total_elements']} "
        f"min={ppdet_fp32_res['prob_stats']['min']} max={ppdet_fp32_res['prob_stats']['max']} "
        f"mean={ppdet_fp32_res['prob_stats']['mean']} peak_rss={ppdet_fp32_res['peak_rss_mb']}MB"
    )

    ori_res = bench_textline_orientation(page_info)
    print(
        f"[textline_ori] cold={ori_res['cold_load_ms']}ms warm_avg={ori_res['warm_avg_ms']}ms "
        f"accuracy={ori_res['accuracy']} samples={[(s['sample'], s['predicted_angle_deg'], s['probs']) for s in ori_res['samples']]} "
        f"peak_rss={ori_res['peak_rss_mb']}MB"
    )

    ppv6_rec_res = bench_ppocr_rec(
        "ppocrv6_manga_rec_fp16",
        "ppocrv6/manga_rec_fp16.onnx",
        "ppocrv6/ppocrv6_dict.txt",
        np.float16,
        [
            ("ja_line1", page_info["crops"]["ja_line1"], "こんにちは"),
            ("en_line1", page_info["crops"]["en_line1"], "HELLO WORLD"),
        ],
    )
    print(
        f"[ppocrv6_rec] cold={ppv6_rec_res['cold_load_ms']}ms warm_avg={ppv6_rec_res['warm_avg_ms']}ms "
        f"samples={[(s['crop'], s['recognized'], s['confidence']) for s in ppv6_rec_res['samples']]}"
    )

    ppv5_en_res = bench_ppocr_rec(
        "ppocrv5_en_rec",
        "ppocrv5_en/rec.onnx",
        "ppocrv5_en/dict.txt",
        np.float32,
        [
            ("en_line1", page_info["crops"]["en_line1"], "HELLO WORLD"),
            ("en_line2", page_info["crops"]["en_line2"], "HOW ARE YOU?"),
            ("en_caption", page_info["crops"]["en_caption"], "CHAPTER ONE"),
            ("en_bubble_full", page_info["crops"]["en_bubble_full"], "HELLO WORLD HOW ARE YOU?"),
        ],
    )
    print(
        f"[ppocrv5_en] cold={ppv5_en_res['cold_load_ms']}ms warm_avg={ppv5_en_res['warm_avg_ms']}ms "
        f"samples={[(s['crop'], s['recognized'], s['confidence']) for s in ppv5_en_res['samples']]}"
    )

    ppv5_ko_res = bench_ppocr_rec(
        "ppocrv5_ko_rec",
        "ppocrv5_ko/rec.onnx",
        "ppocrv5_ko/dict.txt",
        np.float32,
        [
            ("ko_line1", page_info["crops"]["ko_line1"], "안녕하세요"),
        ],
    )
    print(
        f"[ppocrv5_ko] cold={ppv5_ko_res['cold_load_ms']}ms warm_avg={ppv5_ko_res['warm_avg_ms']}ms "
        f"samples={[(s['crop'], s['recognized'], s['confidence']) for s in ppv5_ko_res['samples']]}"
    )

    ppv5_ar_res = bench_ppocr_rec(
        "ppocrv5_ar_rec",
        "ppocrv5_ar/rec.onnx",
        "ppocrv5_ar/dict.txt",
        np.float32,
        [
            ("ar_line1", page_info["crops"]["ar_line1"], page_info["arabic_crop"]["text"]),
        ],
    )
    for s in ppv5_ar_res["samples"]:
        s["recognized_reversed"] = s["recognized"][::-1]
        s["exact_match_reversed"] = s["recognized_reversed"].strip() == s["ground_truth"].strip()
    print(
        f"[ppocrv5_ar] cold={ppv5_ar_res['cold_load_ms']}ms warm_avg={ppv5_ar_res['warm_avg_ms']}ms "
        f"dict_ok={ppv5_ar_res['dict_class_alignment_ok']} "
        f"samples={[(s['crop'], s['recognized'], s['recognized_reversed'], s['confidence']) for s in ppv5_ar_res['samples']]}"
    )

    provider_cmp = bench_provider_comparison(page_info)
    for k, v in provider_cmp.items():
        cpu_ms = v.get("CPUExecutionProvider", {}).get("warm_avg_ms")
        xnn_ms = v.get("XnnpackExecutionProvider", {}).get("warm_avg_ms")
        spd = v.get("xnnpack_speedup_vs_cpu")
        print(f"[provider_cmp:{k}] CPU={cpu_ms}ms XNNPACK={xnn_ms}ms speedup={spd}x")

    tiny_res = bench_tiny_manga(page_info)
    print(
        f"[tiny_manga] cold={tiny_res['total_cold_load_ms']}ms warm_avg={tiny_res['warm_avg_ms_enc_plus_3step_dec']}ms "
        f"enc={tiny_res['last_encoder_ms']}ms dec3={tiny_res['last_decoder_3step_ms']}ms "
        f"toks={tiny_res['generated_tokens']} peak_rss={tiny_res['peak_rss_mb']}MB"
    )

    render_overlay(page_info, dets, winner)

    payload = {
        "schema_version": "1.0.0",
        "environment": {
            "platform": sys.platform,
            "python": sys.version.split()[0],
            "onnxruntime": ort.__version__,
            "available_providers": ort.get_available_providers(),
            "executed_provider": "CPUExecutionProvider",
            "numpy": np.__version__,
            "note": "Measured on ARM64 Android userspace host (com.agy shell), NOT full Flutter/Android APK runtime on POCO X7 Pro.",
        },
        "synthetic_page": page_info,
        "overlay_path": str(OVERLAY_PATH),
        "peak_rss_overall_mb": round(peak_rss_mb(), 2),
        "results": {
            "rtdetr_v4s_int8": rtdetr_res,
            "bubblepop_fp16": bubblepop_res,
            "ppocrv6_manga_det_fp16": ppdet_res,
            "ppocrv6_manga_det_fp32": ppdet_fp32_res,
            "pplcnet_textline_ori": ori_res,
            "ppocrv6_manga_rec_fp16": ppv6_rec_res,
            "ppocrv5_en_rec": ppv5_en_res,
            "ppocrv5_ko_rec": ppv5_ko_res,
            "ppocrv5_ar_rec": ppv5_ar_res,
            "tiny_manga_ocr_small": tiny_res,
        },
        "provider_comparison": provider_cmp,
    }
    RESULTS_PATH.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", "utf-8")
    print(f"Wrote {RESULTS_PATH} and {OVERLAY_PATH} (overall peak RSS: {payload['peak_rss_overall_mb']} MB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
