import asyncio
import json
import os
import sys
from datetime import datetime, timezone

import httpx
import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

from agents.testing import ScriptedModel, assistant_message, function_call
from fastapi.testclient import TestClient

import main
import workout_agent as wa

LIBRARY = [
    {
        "id": "A", "name": "Bench Press", "equipment_type": "barbell", "body_part": "chest",
        "last_performed": "2026-12-20",
        "last_sets": [{"weight": 135, "reps": 10}, {"weight": 135, "reps": 10}, {"weight": 145, "reps": 8}],
    },
    {"id": "B", "name": "Pull Up", "equipment_type": "repsOnly", "body_part": "back"},
]


def request(**extra):
    return wa.ChatRequest(**{
        "messages": [{"role": "user", "content": "bench 3x10 at 135"}],
        "exercises": LIBRARY,
        "templates": [{"id": "T", "name": "Push", "exercises": [{"exercise_id": "A", "sets": 3}]}],
        "local_time": "2026-12-29T12:00:00-08:00",
        **extra,
    })


def group(count=1, **values):
    return {"count": count, "weight": None, "reps": None, "distance": None, "seconds": None, "rpe": None, **values}


def entry(ref=None, new=None, sets=()):
    return {"exercise_ref": ref, "new_exercise": new, "sets": list(sets)}


def draft(*exercises, **extra):
    return {
        "action": "start", "name": "Push", "notes": None, "template_ref": None,
        "performed_at": None, "duration_minutes": None, "exercises": list(exercises), **extra,
    }


def new(name, equipment="barbell", body="back"):
    return {"name": name, "equipment_type": equipment, "body_part": body, "rest_seconds": 90, "notes": None}


def build(data, **req):
    return wa.build_draft(wa.DraftInput(**data), wa.ChatContext(request(**req), None, None))


def test_expands_set_groups_and_uses_library_identity():
    result = build(draft(entry("e1", sets=[group(3, weight=135, reps=10), group(weight=155, reps=5)])))
    assert result.exercises[0].exercise_id == "A"
    assert [(s.weight, s.reps) for s in result.exercises[0].sets] == [(135, 10)] * 3 + [(155, 5)]


def test_new_exercise_is_created_unless_it_already_exists():
    sets = [group(3, weight=100, reps=8)]
    result = build(draft(entry(new=new("Meadows  Row"), sets=sets), entry(new=new("bench press"), sets=sets)))
    assert (result.exercises[0].exercise_id, result.exercises[0].name) == (None, "Meadows Row")
    assert result.exercises[1].exercise_id == "A"


@pytest.mark.parametrize("data,req,message", [
    (draft(entry("e9", sets=[group(reps=5)])), {}, "no exercise e9"),
    (draft(entry("e2", sets=[group(weight=25, reps=5)])), {}, "only records reps"),
    (draft(entry("e1")), {}, "no sets"),
    (draft(entry("e1", new("X"), [group(reps=5)])), {}, "exactly one"),
    (draft(entry("e1", sets=[group(reps=5)])), {"active_workout": {"name": "Legs"}}, "add_to_active"),
    (draft(entry("e1", sets=[group(reps=5)]), action="add_to_active"), {}, "No workout"),
    (draft(entry("e1", sets=[group(reps=5)]), action="log"), {}, "performed_at"),
    (draft(entry("e1", sets=[group(reps=5)]), action="log", performed_at="2026-12-29T11:30",
           duration_minutes=60), {}, "future"),
    (draft(entry("e1", sets=[group(reps=5)]), action="template", template_ref="t7"), {}, "no template t7"),
    (draft(entry("e1"), action="exercises"), {}, "already in the library"),
])
def test_rejects_unusable_drafts(data, req, message):
    with pytest.raises(wa.DraftError, match=message):
        build(data, **req)


def test_log_and_template_actions():
    sets = [group(3, reps=5)]
    log = build(draft(entry("e1", sets=sets), action="log", performed_at="2026-12-28T17:30", duration_minutes=45))
    assert (log.performed_at, log.duration_minutes) == ("2026-12-28T17:30", 45)
    assert build(draft(entry("e1", sets=sets), action="template", template_ref="t1")).template_id == "T"


def test_prompt_has_library_history_and_current_draft():
    current = build(draft(entry("e1", sets=[group(3, weight=135, reps=10)])))
    text = wa.build_instructions(wa.ChatContext(request(draft=current), None, None))
    assert "e1 | Bench Press | barbell | chest | 2026-12-20: 2 sets of 135 lb x 10; 1 set of 145 lb x 8" in text
    assert "- Bench Press [e1] (barbell): 3 sets of 135 lb x 10" in text


def test_agent_recovers_from_a_rejected_draft():
    """Runs the real SDK loop, including its tool schemas, against a scripted model."""
    bad = draft(entry("e2", sets=[group(3, weight=25, reps=5)]))
    good = draft(entry(new=new("Pull Up", "weightedBodyweight"), sets=[group(3, weight=25, reps=5)]))
    model = ScriptedModel([
        [function_call("save_draft", {"draft": bad}, call_id="c1")],
        [function_call("save_draft", {"draft": good}, call_id="c2")],
        [assistant_message("Ready.")],
    ])
    response = asyncio.run(wa.run_chat(request(), None, None, model=model))
    model.assert_complete()
    assert "Not saved" in json.dumps(model.calls[1].input, default=str)
    assert response.reply == "Ready."
    assert response.draft.exercises[0].equipment_type == "weightedBodyweight"


class FakeCursor:
    def __init__(self, docs): self.docs = docs
    def sort(self, *_): return self
    def limit(self, *_): return self
    async def __aiter__(self):
        for doc in self.docs:
            yield doc


class FakeCollection:
    def __init__(self, docs): self.docs, self.queries = docs, []
    def find(self, query):
        self.queries.append(query)
        return FakeCursor(self.docs)
    async def find_one(self, query):
        return {"_id": "U"} if query == {"api_key": "good"} else None


def test_history_tools_only_read_the_callers_workouts():
    workouts = FakeCollection([{
        "started_at": datetime(2026, 12, 1, tzinfo=timezone.utc), "name": "Push",
        "exercises": [{"exercise_name": "Bench Press", "equipment_type": "barbell",
                       "sets": [{"order": 0, "weight": 130.0, "reps": 9}]}],
    }])
    model = ScriptedModel([
        [function_call("get_recent_workouts", {"limit": 5, "name_contains": "pu"}, call_id="c1"),
         function_call("get_exercise_history", {"exercise_ref": "e1", "limit": 5}, call_id="c2")],
        [assistant_message("Done.")],
    ])
    asyncio.run(wa.run_chat(request(), {"workouts": workouts}, "U", model=model))
    assert [q["user_id"] for q in workouts.queries] == ["U", "U"]
    assert json.dumps(model.calls[1].input, default=str).count("1 set of 130 lb x 9") == 2


def test_endpoint(monkeypatch):
    monkeypatch.setattr(main, "get_db", lambda: {"users": FakeCollection([])})
    client = TestClient(main.app)  # no lifespan: APNS and Mongo aren't needed here
    body = request().model_dump(mode="json")
    auth = {"Authorization": "Bearer good"}

    assert client.post("/api/chat/workout", json=body).status_code == 401
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    assert client.post("/api/chat/workout", json=body, headers=auth).status_code == 503

    monkeypatch.setenv("OPENAI_API_KEY", "test")
    async def fake(req, db, user_id):
        return wa.ChatResponse(reply=f"hi {user_id}", draft=None)
    monkeypatch.setattr(wa, "run_chat", fake)
    assert client.post("/api/chat/workout", json=body, headers=auth).json() == {"reply": "hi U", "draft": None}

    async def broken(req, db, user_id):
        raise main.AgentsException("secret detail")
    monkeypatch.setattr(wa, "run_chat", broken)
    failed = client.post("/api/chat/workout", json=body, headers=auth)
    assert failed.status_code == 500 and "secret" not in failed.text

    async def expired(req, db, user_id):
        response = httpx.Response(401, request=httpx.Request("POST", "https://api.openai.com"))
        raise main.AuthenticationError("key detail", response=response, body=None)
    monkeypatch.setattr(wa, "run_chat", expired)
    failed = client.post("/api/chat/workout", json=body, headers=auth)
    assert failed.status_code == 500 and "expired" in failed.json()["error"]
