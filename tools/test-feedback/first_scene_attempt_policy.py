"""Pure, bounded first-scene grouping policy; no live capture integration.

Input scope must come from an independently validated native process instance.
A PID, binary UUID or job window is not sufficient provenance. Never publish
scope or ordinal, and never infer GPU presentation from a sheet outcome.
"""
import re

from collect_first_scene_trace import MAX_EVENTS, STAGES

_SCOPE = re.compile(r"[0-9a-f]{32}")
_TERMINALS = frozenset(("sceneAccepted", "watchdogTimedOut", "attemptRetired"))
_ALLOWED = STAGES | _TERMINALS
_REQUIRED = frozenset(("prepared", "navigationStarted", "navigationFinished",
                       "receiverAttached"))
# Receiver attachment may precede navigation start (cold launch), or follow
# navigation finish (prewarm transfer). Only enforce actual causal edges.
_PREREQUISITES = {
    "navigationFinished": frozenset(("navigationStarted",)),
    "speculativeAccepted": frozenset(("speculativeReceived",)),
    "speculativeRejected": frozenset(("speculativeReceived",)),
    "attachedReceived": frozenset(("receiverAttached",)),
    "attachedBridgeAccepted": frozenset(("attachedReceived",)),
    "attachedBridgeRejected": frozenset(("attachedReceived",)),
    "hostProjectionRejected": frozenset(("reducerAccepted",)),
    "sheetCallbackInvoked": frozenset(("reducerAccepted", "receiverAttached")),
}
MAX_ORDINAL = 65_535


def _report(status, attempts=()):
    return {"status": status, "attempts": list(attempts)}


def group_attempts(records, *, capture_complete):
    """Group only normalized records; caller must validate scope provenance.

    Output is diagnostic evidence only. Incomplete or malformed input yields
    no attempt classification. Per-group ambiguity also fails closed globally
    so that a partial capture cannot be presented as a complete set.
    """
    if capture_complete is not True:
        return _report("indeterminate")
    if not isinstance(records, (list, tuple)):
        return _report("invalid")
    if len(records) > MAX_EVENTS:
        return _report("overflow")
    groups = {}
    last_ordinal = {}
    for record in records:
        if not isinstance(record, dict) or set(record) != {
            "scope", "ordinal", "stage"
        }:
            return _report("invalid")
        scope, ordinal, stage = (
            record["scope"], record["ordinal"], record["stage"]
        )
        if (
            not isinstance(scope, str)
            or len(scope) != 32
            or _SCOPE.fullmatch(scope) is None
            or type(ordinal) is not int
            or not 1 <= ordinal <= MAX_ORDINAL
            or not isinstance(stage, str)
            or len(stage) > 32
            or stage not in _ALLOWED
        ):
            return _report("invalid")
        key = (scope, ordinal)
        if key not in groups:
            if stage != "prepared" or ordinal <= last_ordinal.get(scope, 0):
                return _report("indeterminate")
            last_ordinal[scope] = ordinal
            groups[key] = []
        elif ordinal != last_ordinal[scope]:
            # A superseded native document cannot receive new observations.
            return _report("indeterminate")
        stages = groups[key]
        if stage in stages or (stages and stages[-1] in _TERMINALS):
            return _report("indeterminate")
        if not _PREREQUISITES.get(stage, frozenset()).issubset(stages):
            return _report("indeterminate")
        # Explicit retirement can precede attachment or navigation completion.
        # It is not readiness evidence; only the positive/timeout outcomes
        # retain the full milestone requirement. The caller still owns proof
        # of complete capture and the actual native terminal event.
        if stage in ("sceneAccepted", "watchdogTimedOut") and not _REQUIRED.issubset(stages):
            return _report("indeterminate")
        if stage == "sceneAccepted" and "sheetCallbackInvoked" not in stages:
            return _report("indeterminate")
        stages.append(stage)

    attempts = []
    for stages in groups.values():
        if stages[-1] not in _TERMINALS:
            return _report("indeterminate")
        # A sheet acceptance needs positive reducer evidence. A timeout is
        # an actual sheet outcome, not inferred from missing producer events.
        if stages[-1] == "sceneAccepted" and "reducerAccepted" not in stages:
            return _report("indeterminate")
        attempts.append({"outcome": stages[-1], "stages": stages})
    return _report("classified" if attempts else "empty", attempts)
