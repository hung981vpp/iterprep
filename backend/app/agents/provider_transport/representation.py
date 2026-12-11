"""New-adapter float32 boundary. Legacy RAG vector validation is unchanged."""

import math
import struct

from app.rag.pipeline import vector


def float32_vector(values, dimensions: int) -> tuple[float, ...]:
    checked = vector(values, dimensions)
    # IEEE-754 binary32 conversion matches the target pgvector representation.
    # Do not clip, normalize, rescale or replace overflow with infinity.
    converted = tuple(struct.unpack("<f", struct.pack("<f", v))[0] for v in checked)
    if any(not math.isfinite(v) for v in converted) or not any(v != 0 for v in converted):
        raise ValueError("Invalid float32 embedding")
    return converted
