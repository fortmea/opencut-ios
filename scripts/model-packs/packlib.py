"""Shared helpers for building OpenCut model packs (`<Name>.opencutmodel` folders).

Pack format (spec 052-model-packs, charter 2026-12-08):

    <Name>.opencutmodel/
        manifest.json     format 1, see write_manifest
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
) -> dict:
    """Writes `destination` (a `.opencutmodel` folder) from scratch and returns the manifest."""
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
