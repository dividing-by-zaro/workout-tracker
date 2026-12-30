"""Replays every user capability and checks the fixture the iPhone tests use.

Run `uv run python tests/test_capabilities.py` to regenerate the fixture.
"""

import json
from pathlib import Path

import pytest

from harness import apply_response, final_state, run_scripted, wa, ws
from capabilities import CASES, NOW

FIXTURE = Path(__file__).parents[2] / "KilnTests" / "capabilities.json"


@pytest.mark.parametrize("case", CASES, ids=lambda c: c.id)
def test_capability(case):
    response = run_scripted(case)
    end = final_state(apply_response(case, response), response)
    assert case.check(end), json.dumps(end, indent=1)
    if not end["unchanged"]:
        idle = wa.ChatResponse(reply="")
        assert not passes(case, final_state(apply_response(case, idle), idle)), "passes even when nothing is done"


def passes(case, end) -> bool:
    try:
        return bool(case.check(end))
    except (LookupError, StopIteration, TypeError, AttributeError):
        return False  # the thing the check looks for isn't there


def build_fixture() -> str:
    cases = []
    for case in CASES:
        response = run_scripted(case)
        cases.append({
            "id": case.id,
            "snapshot": ws.Snapshot(**case.state).model_dump(exclude_none=True),
            "response": response.model_dump(exclude_none=True),
            "expected": final_state(apply_response(case, response), response),
        })
    # One case per line keeps the file small and its diffs readable.
    lines = ",\n".join(json.dumps(c, sort_keys=True, separators=(",", ":")) for c in cases)
    return f'{{"now":"{NOW}","cases":[\n{lines}\n]}}\n'


def test_iphone_fixture_is_current():
    assert FIXTURE.read_text() == build_fixture(), "Regenerate it: uv run python tests/test_capabilities.py"


def test_every_operation_is_covered():
    used = {c.op for case in CASES for c in run_scripted(case).changes}
    assert used == set(ws.Op.__args__)


if __name__ == "__main__":
    FIXTURE.parent.mkdir(exist_ok=True)
    FIXTURE.write_text(build_fixture())
    print(f"Wrote {FIXTURE}")
