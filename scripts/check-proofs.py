#!/usr/bin/env python3
"""Run MoonBit proofs without cached solver results and check required contracts."""

import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REQUIRED = {
    "core/dan-any-core/src/time": {"can_append_second_digit", "rounded_millis"},
    "core/dan-any-core/src/stream/internal/bounds": {"pull_end"},
    "core/dan-any-lite/src/exporters": {"rounded_time_units"},
    "core/dan-any-core/src/wire": {
        "scan_varint_end_step", "scan_varint_end", "advance_fixed",
        "advance_length_delimited", "make_wire_field",
    },
    "core/dan-any-core/src/batch_wire": {
        "chunk_count_for", "chunk_range", "record_chunk_index", "update_position_bounds",
    },
    "adapters/baha/common/src/common": {
        "fontsize_tier", "time_units_to_ms_checked", "ms_to_time_units_checked",
    },
    "adapters/sohu/common/src/sem": {"rounded_seconds"},
    "plugins/curation/src/curation": {"time_gap", "align_shift_ms", "align_scale_ms"},
    "plugins/timeline/src/timeline/internal/bounds": {
        "timeline_shift", "combine_scaled_offset", "combine_high_offset",
        "in_clip_window", "apply_negative_policy",
    },
    "plugins/analytics/src/analytics/internal/bounds": {
        "resolve_auto_granularity", "heatmap_bucket_count", "heatmap_bucket_index",
        "heatmap_bucket_time_ms", "take_limit", "step_limit",
    },
    "plugins/federation-dedupe/src/federation_dedupe/internal/rules": {"classify_record"},
    "plugins/detaolu/src/detaolu/internal/rules": {"step_stop", "cluster_duration_ms"},
    "plugins/native-downgrade/src/native_downgrade/internal/rules": {
        "bounded_meta_index", "classify_unparseable",
    },
    "plugins/weight-formula/src/weight_formula/internal/rules": {
        "accumulate_decimal_digit", "choose_like_max", "bounded_meta_index",
    },
    "plugins/transform/src/transform/internal/rules": {
        "clamp_byte", "resolve_cycle_ms", "compare_pos_index", "clamp_sample_index",
    },
    "core/dan-any-lite/src/model": {"pools_fit"},
    "core/dan-any-core/src/processing/internal/ranks": {
        "merge_byte_rank", "merge_semantic_rank", "in_time_range",
        "normalize_step_budget", "group_merged_count",
    },
    "core/dan-any-core/src/validation/internal/rules": {
        "check_tag_consistency", "is_valid_gradient_stop_count", "is_valid_permille",
        "is_valid_angle_deg", "is_digest_length_valid",
    },
}


def check_reports(verif):
    reports = {p.parent.relative_to(verif).as_posix(): p for p in verif.rglob("*.proof.json")}
    enabled = {
        f.parent.relative_to(ROOT).as_posix()
        for tree in ("core", "adapters", "plugins", "utils")
        for f in (ROOT / tree).rglob("moon.pkg")
        if re.search(r"(?m)^\s*proof_enabled\s*=\s*true\b", f.read_text())
    }
    if enabled != REQUIRED.keys():
        raise SystemExit(f"Proof package list mismatch: {sorted(enabled ^ REQUIRED.keys())}")
    missing = enabled - reports.keys()
    if missing:
        raise SystemExit(f"Missing proof reports: {sorted(missing)}")
    for package, report in reports.items():
        data = json.loads(report.read_text())
        summary = data["summary"]
        if (data["result"] != "success" or data["failures"] or summary["valid"] < len(REQUIRED[package])
                or any(n for key, n in summary.items() if key != "valid")):
            raise SystemExit(f"Unproved goals in {package}: {summary}")
        for source in (ROOT / package).glob("*.mbt*"):
            if source.suffix in {".mbt", ".mbtp"} and re.search(
                r"\bproof_axiomatized\s*:|\bproof_assume\b|#proof_(?:external|import)\b", source.read_text()
            ):
                raise SystemExit(f"Unreviewed proof assumption in {source}")
        required = REQUIRED[package]
        whyml, = report.parent.glob("pkg_*.mlw")
        verified = set()
        for block in re.split(r"(?m)(?=^  \S)", whyml.read_text()):
            name = re.match(r"  let (?:rec )?(?:ghost )?(\w+)\b", block)
            if name and re.search(r"(?m)^    (ensures|returns) \{", block):
                verified.add(name[1])
        if required != verified:
            raise SystemExit(f"Contract list mismatch in {package}: {sorted(required ^ verified)}")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="dan-any-prove-") as build:
        result = subprocess.run(["moon", "prove", "--deny-warn", "--target-dir", build], cwd=ROOT)
        if result.returncode:
            raise SystemExit(result.returncode)
        check_reports(Path(build) / "verif")
