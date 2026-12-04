"""Internal scoped trace wire decoder; never establishes log provenance."""
import re

from collect_first_scene_trace import STAGES
from first_scene_attempt_policy import MAX_ORDINAL

PREFIX = "player first-scene scoped document: "
_STEM = PREFIX.rstrip()
_ALLOWED = STAGES | frozenset(("sceneAccepted", "watchdogTimedOut", "attemptRetired"))
_MAX_MESSAGE = len(PREFIX) + 32 + 1 + 5 + 1 + max(map(len, _ALLOWED))
_WIRE = re.compile(r"([0-9a-f]{32}) ([1-9][0-9]{0,4}) ([A-Za-z]{1,32})", re.ASCII)


def decode_scoped_message(message):
    """Return (status, internal record or None); never log or publish the record.

    The caller must independently validate the origin, capture completeness
    and process-instance provenance. A valid wire message is not evidence of
    an actual native event. Non-scoped legacy messages remain unrelated.
    """
    if not isinstance(message, str):
        return "invalid", None
    if not message.startswith(_STEM):
        return "unrelated", None
    if len(message) > _MAX_MESSAGE or not message.startswith(PREFIX):
        return "invalid", None
    match = _WIRE.fullmatch(message[len(PREFIX):])
    if match is None:
        return "invalid", None
    scope, raw_ordinal, stage = match.groups()
    ordinal = int(raw_ordinal)
    if ordinal > MAX_ORDINAL or stage not in _ALLOWED:
        return "invalid", None
    return "decoded", {"scope": scope, "ordinal": ordinal, "stage": stage}
