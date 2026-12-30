"""Edge cases beyond the capability list: bad edits, stale data, several turns, the endpoint."""

import asyncio
import json

import httpx
import pytest
from fastapi.testclient import TestClient

from harness import make_request, run_scripted, scripted, wa, ws
from capabilities import BLANK, Case, add, chart, details, draft, edit, exercise, g, lib, new, session, snapshot, template, upd

import main


def run(*calls, state=None, **extra):
    return run_scripted(Case("x", "x", "hi", list(calls), None, snapshot() if state is None else state), **extra)


def tool_replies(*calls, state=None, **extra):
    model = scripted(calls)
    case = Case("x", "x", "hi", list(calls), None, snapshot() if state is None else state)
    response = asyncio.run(wa.run_chat(make_request(case, **extra), model=model))
    outputs = [i["output"] for i in model.calls[-1].input if i.get("type") == "function_call_output"]
    return response, [str(o) for o in outputs]


@pytest.mark.parametrize("call,state,message", [
    (edit("w1", upd("s99", reps=5)), None, "no set s99"),
    (edit("w9", upd("s1", reps=5)), None, "no workout w9"),
    (edit("w1", upd("s200", reps=5)), None, "no set s200 in w1"),
    (edit("w1", upd("s1", seconds=30)), None, "only records reps, weight"),
    (edit("w1", upd("s1")), None, "at least one value"),
    (edit("w1"), None, "No edits"),
    (edit("w1", add(lib("e5"), [g(weight=25, reps=5)])), None, "only records reps"),
    (edit("w1", add({"exercise_ref": None, "new_exercise": None})), None, "exactly one"),
    (edit("w1", details(duration_minutes=30)), None, "finished workout"),
    (edit("w2", details(performed_at="2026-12-29T17:45", duration_minutes=60)), None, "future"),
    (edit("w1", details(name="  ")), None, "can't be empty"),
    (draft("start", "X", (lib("e1"), [g(reps=5)])), None, "already in progress"),
    (draft("log", "X", (lib("e1"), [g(reps=5)])), None, "needs performed_at"),
    (draft("start", "X", (lib("e1"), [])), BLANK, "no sets"),
    (session("start_template", "t2"), None, "already in progress"),
    (session("start_template", "t9"), BLANK, "no template t9"),
    (session("finish"), BLANK, "No workout is in progress"),
    (session("discard"), BLANK, "No workout is in progress"),
    (session("skip_rest"), None, "No rest timer"),
    (template("t1"), BLANK, "Nothing to change"),
    (template("t1", (lib("e1"), 3, [g(2, reps=5)])), BLANK, "targets has 2"),
    (exercise("e8", name="lat  PULLDOWN"), None, "Merging"),
    (("create_exercise", {"exercise": new("bench press", "barbell", "chest")["new_exercise"]}), None, "already exists as e1"),
    (("merge_exercises", {"source_ref": "e1", "into_ref": "e1"}), None, "into itself"),
    (("delete_item", {"ref": "w1"}), None, "isn't a finished workout"),
    (("delete_item", {"ref": "x1"}), None, "isn't a finished workout"),
    (chart(range="custom", start="2026-12-01", end="2026-11-01"), None, "after end_date"),
    (chart(range="custom"), None, "needs start_date"),
    (chart("c9"), None, "no graph c9"),
])
def test_impossible_requests_change_nothing(call, state, message):
    response, replies = tool_replies(call, state=state)
    assert message in replies[0]
    assert response.changes == [] and response.draft is None


def test_finish_and_update_needs_a_template():
    state = snapshot()
    state["active"].pop("template_id")
    assert "didn't come from a template" in tool_replies(session("finish_and_update_template"), state=state)[1][0]


def test_edits_in_one_call_are_all_or_nothing():
    response = run(edit("w1", add(new("Face Pull", "machineOther", "shoulders")), upd("s99", reps=1)))
    assert response.changes == []


def test_later_edits_can_use_new_refs():
    response = run(
        edit("w1", add(new("Face Pull", "machineOther", "shoulders"), [g(2, weight=30, reps=15)])),
        edit("w1", upd("n3", weight=35), {"kind": "move_exercise", "entry_ref": "n2", "position": 1}))
    assert [c.op for c in response.changes] == ["create_exercise", "add_exercise", "update_sets", "move_exercise"]
    assert response.changes[2].summary == "Face Pull set 1: 35 lb"


def test_changes_add_up_across_turns_without_reusing_refs():
    first = run(edit("w1", add(lib("e4"), [g(weight=100, reps=10)])))
    second = run(edit("w1", add(lib("e5"), [g(reps=8)])), changes=first.changes)
    assert len(second.changes) == 2
    assert second.changes[1].entry_id not in {second.changes[0].entry_id, *(s.id for s in second.changes[0].sets)}


def test_refs_already_on_the_phone_are_not_reused():
    state = snapshot()
    state["active"]["exercises"][0]["sets"][0]["id"] = "n7"
    assert run(edit("w1", add(lib("e4"), [g(reps=5)])), state=state).changes[0].entry_id == "n8"


def test_stale_pending_changes_are_dropped_and_explained():
    old = run(edit("w1", {"kind": "remove_sets", "set_refs": ["s3"]})).changes
    state = snapshot()
    state["active"]["exercises"][0]["sets"].pop()  # the user removed it by hand
    case = Case("x", "x", "hi", [], None, state)
    context = wa.ChatContext(request=make_request(case, changes=old))
    assert context.changes == [] and "were dropped" in wa.build_instructions(context)


def test_clear_pending():
    first = run(edit("w1", upd("s2", reps=5)))
    assert run(("clear_pending", {}), changes=first.changes).changes == []


def test_cannot_edit_sets_of_a_workout_that_has_not_started():
    replies = tool_replies(session("start_template", "t2"), edit("n1", upd("pending", reps=3)), state=BLANK)[1]
    assert "hasn't started yet" in replies[1]


def test_finish_then_start_something_new():
    response = run(session("finish"), draft("start", "Arms", (new("Curl", "dumbbell", "arms"), [g(3, weight=20, reps=12)])))
    assert [c.op for c in response.changes] == ["finish_workout"] and response.draft.action == "start"


def test_new_exercise_matching_the_library_is_reused():
    response = run(edit("w1", add(new("lat  pulldown", "machineOther", "back"), [g(reps=5)])))
    assert [c.op for c in response.changes] == ["add_exercise"] and response.changes[0].exercise_id == "e4"


def test_permanent_changes_are_flagged_with_what_is_lost():
    change = run(("delete_item", {"ref": "e3"})).changes[0]
    assert change.permanent and change.summary == (
        "Delete exercise Chest Press (Machine/Other) and remove it from 2 workouts, 1 template")
    assert not run(edit("w1", upd("s2", done=True))).changes[0].permanent


def test_template_edit_keeps_existing_targets():
    items = run(template("t2", (lib("e9"), 3, None)), state=BLANK).changes[0]
    state = ws.AppState(ws.Snapshot(**BLANK), make_request(Case("", "", "x", [], None)).local_time)
    state.apply(items)
    assert [p.weight for p in state.template("t2").exercises[0].planned] == [185, 185]


def test_prompt_shows_next_set_refs_and_pending():
    case = Case("x", "x", "hi", [], None)
    changes = run(edit("w1", upd("s2", done=True))).changes
    text = wa.build_instructions(wa.ChatContext(request=make_request(case, changes=changes)))
    assert "set 2 [s2] 135 lb × 10 - done" in text and "set 3 [s3] 140 lb × 8 - NEXT" in text
    assert "- Bench Press set 2: done" in text
    assert "w2 | 2026-12-27T09:00 Sun | Push Day" in text


def test_empty_app():
    response = run(draft("start", "First", (new("Squat", "barbell", "legs"), [g(3, reps=5)])), state={})
    assert response.draft.exercises[0].exercise_id is None


def test_endpoint(monkeypatch):
    class Users:
        async def find_one(self, query):
            return {"_id": "U"} if query == {"api_key": "good"} else None

    monkeypatch.setattr(main, "get_db", lambda: {"users": Users()})
    client = TestClient(main.app)  # no lifespan: APNS and Mongo aren't needed here
    body = make_request(Case("x", "x", "hi", [], None)).model_dump(mode="json")
    auth = {"Authorization": "Bearer good"}

    assert client.post("/api/chat/workout", json=body).status_code == 401
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    assert client.post("/api/chat/workout", json=body, headers=auth).status_code == 503

    monkeypatch.setenv("OPENAI_API_KEY", "test")
    changes = run(edit("w1", upd("s3", clear=["weight"]))).changes

    async def fake(req):
        return wa.ChatResponse(reply="hi", changes=changes)
    monkeypatch.setattr(wa, "run_chat", fake)
    sent = client.post("/api/chat/workout", json=body, headers=auth).json()
    assert sent["changes"][0]["fields"] == ["weight"] and "draft" not in sent

    async def broken(req):
        raise main.AgentsException("secret detail")
    monkeypatch.setattr(wa, "run_chat", broken)
    failed = client.post("/api/chat/workout", json=body, headers=auth)
    assert failed.status_code == 500 and "secret" not in failed.text

    async def expired(req):
        response = httpx.Response(401, request=httpx.Request("POST", "https://api.openai.com"))
        raise main.AuthenticationError("key detail", response=response, body=None)
    monkeypatch.setattr(wa, "run_chat", expired)
    failed = client.post("/api/chat/workout", json=body, headers=auth)
    assert failed.status_code == 500 and "expired" in failed.json()["error"]


def test_changes_survive_the_trip_to_the_phone_and_back():
    sent = [c.model_dump(exclude_none=True) for c in run(edit("w1", upd("s3", clear=["weight"]))).changes]
    again = run(changes=json.loads(json.dumps(sent)))
    assert again.changes[0].fields == ["weight"] and again.changes[0].summary.endswith("clear weight")
