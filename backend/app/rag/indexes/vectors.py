"""VECTOR_FP32_LE_V1 hashes the exact pgvector representation, never normalized data."""

import hashlib
import math
import struct


def canonical_vector(values, dimensions):
    if type(dimensions) is not int or not 1 <= dimensions <= 16000:
        raise ValueError("Invalid vector dimensions")
    if not isinstance(values, (tuple, list)) or len(values) != dimensions:
        raise ValueError("Vector dimension mismatch")
    converted = []
    for v in values:
        if type(v) not in (float, int) or not math.isfinite(v):
            raise ValueError("Invalid vector number")
        try:
            f = struct.unpack("<f", struct.pack("<f", v))[0]
        except (OverflowError, struct.error):
            raise ValueError("Float32 overflow") from None
        if not math.isfinite(f):
            raise ValueError("Nonfinite stored vector")
        converted.append(f)
    if not any(v != 0 for v in converted):
        raise ValueError("Zero vector after float32 conversion")
    data = struct.pack("<I", dimensions) + struct.pack("<" + "f" * dimensions, *converted)
    return tuple(converted), hashlib.sha256(data).hexdigest()
