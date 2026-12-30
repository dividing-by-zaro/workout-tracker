import os
import sys
from datetime import datetime, timezone

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

import glade_sync


@pytest.mark.parametrize("tz", [None, timezone.utc])  # None is what MongoDB returns
def test_stored_and_fresh_workouts_sync_alike(tz):
    doc = {
        "local_id": "x", "name": "Push", "duration_seconds": 1800,
        "started_at": datetime(2026, 12, 29, 2, 30, tzinfo=tz),
        "completed_at": datetime(2026, 12, 29, 3, 0, tzinfo=tz),
    }
    assert glade_sync._is_syncable(doc)
    assert glade_sync._build_glade_payload(doc, True)["date"] == "2026-12-28"  # Pacific day
    assert not glade_sync._is_syncable({**doc, "started_at": datetime(2026, 3, 1, tzinfo=tz)})
