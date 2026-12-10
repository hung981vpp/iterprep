"""Deterministic UTF-8 text/Markdown chunks and model-compatible vectors."""

import hashlib
import math
from uuid import UUID, uuid5

from pydantic import Field

from app.agents.contracts import Strict


class ChunkPolicy(Strict):
    version: str = Field(min_length=1)
    size_chars: int = Field(ge=100, le=12000)
    overlap_chars: int = Field(ge=0, le=1000)


def checksum(data: bytes):
    return hashlib.sha256(data).hexdigest()


def chunk_text(data, source_id, policy, content_type):
    if content_type not in ("text/plain", "text/markdown"):
        raise ValueError("Unsupported source parser")
    if policy.overlap_chars >= policy.size_chars:
        raise ValueError("Invalid chunk overlap")
    text = data.decode("utf-8-sig").replace("\r\n", "\n").replace("\r", "\n")
    if not text.strip() or "\x00" in text:
        raise ValueError("Invalid source text")
    chunks = []
    for ordinal, start in enumerate(range(0, len(text), policy.size_chars - policy.overlap_chars)):
        end = min(start + policy.size_chars, len(text))
        body = text[start:end]
        if body.strip():
            h = checksum(body.encode())
            chunks.append(
                {
                    "id": str(uuid5(UUID(source_id), f"{policy.version}:{ordinal}:{h}")),
                    "ordinal": ordinal,
                    "text_body": body,
                    "locator": f"chars:{start}-{end}",
                    "text_hash": h,
                }
            )
        if end == len(text):
            break
    return chunks


def vector(values, dimensions):
    if not isinstance(values, (list, tuple)) or len(values) != dimensions:
        raise ValueError("Embedding dimension mismatch")
    if any(
        isinstance(x, bool) or not isinstance(x, (float, int)) or not math.isfinite(x)
        for x in values
    ):
        raise ValueError("Invalid embedding")
    norm = math.sqrt(math.fsum(x * x for x in values))
    if not math.isfinite(norm) or norm <= 0:
        raise ValueError("Zero/overflow embedding")
    return [float(x) for x in values]


def pgvector(values):
    return "[" + ",".join(str(x) for x in values) + "]"
