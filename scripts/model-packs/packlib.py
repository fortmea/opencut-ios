"""Shared helpers for building OpenCut model packs (`<Name>.opencutmodel` folders).

Pack format (spec 052-model-packs, charter 2026-12-08):

    <Name>.opencutmodel/
        manifest.json     format 1, see write_pack (kind-specific blocks such as `separation` via `extra`)
        LICENSE.txt       licence of the model weights (and of the code that defines them)
        Model.mlpackage   Core ML ML Program

`sizeBytes` in the manifest is the total size in bytes of every file inside `Model.mlpackage`.
"""

from __future__ import annotations

import json
import os
import shutil
from pathlib import Path

FORMAT = 1
MODEL_NAME = "Model.mlpackage"
LICENCE_NAME = "LICENSE.txt"


def directory_size(path: Path) -> int:
    total = 0
    for root, _dirs, files in os.walk(path):
        for name in files:
            total += (Path(root) / name).stat().st_size
    return total


def strip_volatile_metadata(mlmodel) -> None:
    """Removes the conversion date so that rebuilding gives the same model description."""
    metadata = mlmodel.user_defined_metadata
    if "com.github.apple.coremltools.conversion_date" in metadata:
        del metadata["com.github.apple.coremltools.conversion_date"]


def write_pack(
    destination: Path,
    mlmodel,
    *,
    pack_id: str,
    kind: str,
    name: str,
    version: str,
    licence: str,
    licence_text: str,
    source: str,
    extra: dict | None = None,
) -> dict:
    """Writes `destination` (a `.opencutmodel` folder) from scratch and returns the manifest.

    `extra` holds kind-specific manifest blocks (for example `{"separation": {...}}` for `sourceSeparation`); they are
    written after the common keys and may not replace one of them."""
    if destination.suffix != ".opencutmodel":
        raise ValueError(f"{destination} must end in .opencutmodel")
    if destination.exists():
        shutil.rmtree(destination)
    destination.mkdir(parents=True)

    model_path = destination / MODEL_NAME
    mlmodel.save(str(model_path))
    drop_empty_items(model_path)
    (destination / LICENCE_NAME).write_text(licence_text.rstrip() + "\n", encoding="utf-8")

    manifest = {
        "format": FORMAT,
        "id": pack_id,
        "kind": kind,
        "name": name,
        "version": version,
        "licence": licence,
        "licenceFile": LICENCE_NAME,
        "source": source,
        "model": MODEL_NAME,
        "sizeBytes": directory_size(model_path),
    }
    for key, value in (extra or {}).items():
        if key in manifest:
            raise ValueError(f"extra manifest key {key!r} would replace a common key")
        manifest[key] = value
    (destination / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def describe(model_path: Path) -> str:
    """Input/output description of a saved model, readable on Linux (no Core ML runtime needed)."""
    import coremltools as ct

    model = ct.models.MLModel(str(model_path), skip_model_load=True)
    spec = model.get_spec()
    lines = [f"spec type: {spec.WhichOneof('Type')}, specificationVersion: {spec.specificationVersion}"]
    for kind, features in (("input", spec.description.input), ("output", spec.description.output)):
        for feature in features:
            array = feature.type.multiArrayType
            data_type = type(array).ArrayDataType.Name(array.dataType)
            shape = list(array.shape)
            line = f"{kind} {feature.name}: {data_type} shape={shape}"
            which = array.WhichOneof("ShapeFlexibility")
            if which == "shapeRange":
                ranges = [(r.lowerBound, r.upperBound) for r in array.shapeRange.sizeRanges]
                line += f" range={ranges}"
            elif which == "enumeratedShapes":
                line += f" enumerated={[list(s.shape) for s in array.enumeratedShapes.shapes]}"
            lines.append(line)
    return "\n".join(lines)


def drop_empty_items(package: Path) -> None:
    """Remove Manifest.json entries whose folder is empty: git does not keep empty folders, and Core ML
    refuses a package whose manifest names an item that is missing ("Item does not exist")."""
    manifest_path = package / "Manifest.json"
    manifest = json.loads(manifest_path.read_text())
    entries = manifest["itemInfoEntries"]
    for key, item in list(entries.items()):
        path = package / "Data" / item["path"]
        if path.is_dir() and not any(path.iterdir()):
            path.rmdir()
            del entries[key]
    manifest_path.write_text(json.dumps(manifest, indent=4) + "\n")


def check_separation(block: dict) -> dict:
    """Checks a manifest `separation` block against the rules of the `sourceSeparation` contract (charter 2026-12-09,
    mirrored by the app's manifest validation) and returns it unchanged."""
    keys = {"sampleRate", "nfft", "hop", "segment", "overlap", "stems", "spectral"}
    if set(block) != keys:
        raise ValueError(f"separation keys {sorted(block)} != {sorted(keys)}")
    nfft, hop = block["nfft"], block["hop"]
    if not (isinstance(nfft, int) and nfft >= 64 and nfft & (nfft - 1) == 0):
        raise ValueError(f"nfft {nfft} must be a power of two >= 64")
    if not (isinstance(hop, int) and hop > 0 and nfft % hop == 0):
        raise ValueError(f"hop {hop} must be > 0 and divide nfft")
    if not (isinstance(block["segment"], int) and block["segment"] > 0):
        raise ValueError("segment must be a positive integer")
    if not (isinstance(block["sampleRate"], int) and block["sampleRate"] > 0):
        raise ValueError("sampleRate must be a positive integer")
    if not 0 <= block["overlap"] < 1:
        raise ValueError("overlap must be in [0, 1)")
    stems = block["stems"]
    if not stems or len(set(stems)) != len(stems) or "vocals" not in stems:
        raise ValueError(f"stems {stems} must be non-empty, unique and contain 'vocals'")
    if block["spectral"] != "cac":
        raise ValueError("spectral must be 'cac'")
    return block
