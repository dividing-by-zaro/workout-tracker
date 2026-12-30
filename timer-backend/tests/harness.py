"""Shared by the tests and the live evals: run a case and describe where it ends up."""

import asyncio
import os
import sys

sys.path[:0] = [os.path.dirname(__file__), os.path.dirname(os.path.dirname(__file__))]

from agents.testing import ScriptedModel, assistant_message, function_call

import workout_agent as wa
import workout_state as ws
from capabilities import NOW, Case


def make_request(case: Case, **extra) -> wa.ChatRequest:
    return wa.ChatRequest(**{
        "messages": [{"role": "user", "content": case.say}],
        "snapshot": case.state, "local_time": NOW, **extra})


def scripted(calls) -> ScriptedModel:
    steps = [[function_call(name, args, call_id=f"c{i}")] for i, (name, args) in enumerate(calls)]
    return ScriptedModel([*steps, [assistant_message("Ready.")]])


def run_scripted(case: Case, **extra) -> wa.ChatResponse:
    model = scripted(case.calls)
    response = asyncio.run(wa.run_chat(make_request(case, **extra), model=model))
    model.assert_complete()
    return response


def apply_response(case: Case, response: wa.ChatResponse) -> ws.AppState:
    """What the phone should look like after the user applies everything."""
    request = make_request(case)
    state = ws.AppState(request.snapshot, request.local_time)
    for change in response.changes:
        state.apply(change.model_copy(deep=True))
    if response.draft:
        _apply_draft(state, response.draft)
    return state


def _apply_draft(state: ws.AppState, draft: wa.WorkoutDraft) -> None:
    refs = []
    for item in draft.exercises:
        match = state.find_identity(item.name, item.equipment_type)
        if match is None:
            match = ws.Exercise(id=f"d{len(state.data.exercises)}", name=item.name, equipment_type=item.equipment_type,
                                body_part=item.body_part, rest_seconds=item.rest_seconds, notes=item.notes)
            state.data.exercises.append(match)
        refs.append(match.id)
    if draft.action == "template":
        state.data.templates.append(ws.Template(id="dt", name=draft.name, exercises=[
            ws.TemplateItem(exercise_id=r, sets=len(i.sets)) for r, i in zip(refs, draft.exercises)]))
        return
    logged = draft.action == "log"
    workout = ws.Workout(
        id="dw", name=draft.name, notes=draft.notes, started_at=draft.performed_at or state.now.strftime("%Y-%m-%dT%H:%M"),
        duration_minutes=draft.duration_minutes,
        exercises=[ws.Entry(id="dx", exercise_id=r, sets=[ws.SetState(id="ds", done=logged, **v.model_dump()) for v in i.sets])
                   for r, i in zip(refs, draft.exercises)])
    if logged:
        state.data.workouts.append(workout)
        state._sort_workouts()
    else:
        assert state.data.active is None
        state.data.active = workout


def final_state(state: ws.AppState, response: wa.ChatResponse) -> dict:
    """The end state without refs, so Python, Swift and live-model results compare equal."""
    data, by_id = state.data, {e.id: e for e in state.data.exercises}

    def workout(w):
        return {
            "name": w.name, "notes": w.notes, "started_at": w.started_at, "duration_minutes": w.duration_minutes,
            "exercises": [{
                "name": by_id[e.exercise_id].name, "equipment_type": by_id[e.exercise_id].equipment_type,
                "sets": [[s.weight, s.reps, s.distance, s.seconds, s.done] for s in e.sets],
            } for e in w.exercises]}

    return {
        "exercises": sorted((e.model_dump(exclude={"id"}) for e in data.exercises), key=lambda e: (e["name"], e["equipment_type"])),
        "templates": sorted(({"name": t.name, "exercises": [[by_id[i.exercise_id].name, i.sets] for i in t.exercises]}
                             for t in data.templates), key=lambda t: t["name"]),
        "active": workout(data.active) if data.active else None,
        "workouts": [workout(w) for w in data.workouts],
        "charts": [[by_id[c.exercise_id].name, c.metric, c.range, c.start_date, c.end_date] for c in data.charts],
        "alert_sound": data.alert_sound,
        "rest_timer_running": data.rest_timer_running,
        "logged_out": state.logged_out,
        "unchanged": not response.changes and response.draft is None,
    }
