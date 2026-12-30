"""Everything a user can do in Kiln, as things they might say to the chat.

One list, used three ways:
  * test_capabilities.py replays `calls` through the real Agents SDK loop with a
    scripted model and checks the resulting state. No API key needed.
  * KilnTests replays the resulting changes against SwiftData on the phone side and
    must end in the same state (fixture: KilnTests/capabilities.json).
  * evals/run.py sends `say` to the real model and applies the same `check`.

`check` gets the end state from `final_state` as plain nested lists and dicts.
"""

from dataclasses import dataclass, field
from typing import Any, Callable

NOW = "2026-12-29T18:00:00-08:00"


def s(id, weight=None, reps=None, done=True, **more):
    return {"id": id, "weight": weight, "reps": reps, "done": done, **more}


def snapshot(active=True, **overrides):
    """A small but realistic app state. Refs look like the ones the phone sends."""
    data = {
        "exercises": [
            {"id": "e1", "name": "Bench Press", "equipment_type": "barbell", "body_part": "chest", "rest_seconds": 120, "notes": "Slow eccentric"},
            {"id": "e2", "name": "Chest Press", "equipment_type": "dumbbell", "body_part": "chest", "rest_seconds": 120},
            {"id": "e3", "name": "Chest Press", "equipment_type": "machineOther", "body_part": "chest", "rest_seconds": 90},
            {"id": "e4", "name": "Lat Pulldown", "equipment_type": "machineOther", "body_part": "back", "rest_seconds": 120},
            {"id": "e5", "name": "Pull Up", "equipment_type": "repsOnly", "body_part": "back", "rest_seconds": 120},
            {"id": "e6", "name": "Plank", "equipment_type": "duration", "body_part": "core", "rest_seconds": 60},
            {"id": "e7", "name": "Running", "equipment_type": "distance", "body_part": "cardio", "rest_seconds": 120},
            {"id": "e8", "name": "Pulldowns", "equipment_type": "machineOther", "body_part": "back", "rest_seconds": 60, "notes": "Wide grip"},
            {"id": "e9", "name": "Squat", "equipment_type": "barbell", "body_part": "legs", "rest_seconds": 180},
        ],
        "templates": [
            {"id": "t1", "name": "Push Day", "exercises": [
                {"exercise_id": "e1", "sets": 3}, {"exercise_id": "e3", "sets": 3}]},
            {"id": "t2", "name": "Leg Day", "exercises": [
                {"exercise_id": "e9", "sets": 2, "planned": [{"weight": 185, "reps": 5}, {"weight": 185, "reps": 5}]},
                {"exercise_id": "e6", "sets": 2}]},
        ],
        "active": None,
        "workouts": [
            {"id": "w2", "name": "Push Day", "template_id": "t1", "started_at": "2026-12-27T09:00", "duration_minutes": 50, "exercises": [
                {"id": "x20", "exercise_id": "e1", "sets": [s("s200", 135, 10), s("s201", 135, 10), s("s202", 140, 8)]},
                {"id": "x21", "exercise_id": "e3", "sets": [s("s210", 90, 12), s("s211", 90, 12)]}]},
            {"id": "w3", "name": "Pull Day", "started_at": "2026-12-25T10:30", "duration_minutes": 40, "exercises": [
                {"id": "x30", "exercise_id": "e4", "sets": [s("s300", 100, 10), s("s301", 100, 10)]},
                {"id": "x31", "exercise_id": "e8", "sets": [s("s310", 80, 12)]},
                {"id": "x32", "exercise_id": "e5", "sets": [s("s320", None, 8), s("s321", None, 6)]}]},
        ],
        "charts": [{"id": "c1", "exercise_id": "e1", "metric": "totalVolume", "range": "sixMonths"}],
        "alert_sound": "Default",
        "rest_timer_running": False,
    }
    if active:
        data["active"] = {
            "id": "w1", "name": "Push Day", "template_id": "t1", "started_at": "2026-12-29T17:30", "exercises": [
                {"id": "x1", "exercise_id": "e1", "sets": [s("s1", 135, 10), s("s2", 135, 10, False), s("s3", 140, 8, False)]},
                {"id": "x2", "exercise_id": "e3", "sets": [s("s4", 90, 12, False), s("s5", 90, 12, False)]}]}
    return {**data, **overrides}


@dataclass
class Case:
    id: str
    area: str
    say: str
    calls: list[tuple[str, dict]]
    check: Callable[[dict], Any]
    state: dict = field(default_factory=snapshot)


# --- Helpers for writing calls and checks ---

def g(count=1, **values):
    return {"count": count, "weight": None, "reps": None, "distance": None, "seconds": None, "rpe": None, **values}


def lib(ref):
    return {"exercise_ref": ref, "new_exercise": None}


def new(name, equipment, body, rest=120):
    return {"exercise_ref": None, "new_exercise": {
        "name": name, "equipment_type": equipment, "body_part": body, "rest_seconds": rest, "notes": None}}


def edit(workout, *edits):
    return ("edit_workout", {"workout_ref": workout, "edits": list(edits)})


def upd(*refs, done=None, clear=(), **values):
    base = {"weight": None, "reps": None, "distance": None, "seconds": None, "rpe": None, **values}
    return {"kind": "update_sets", "set_refs": list(refs), "done": done, "clear": list(clear), **base}


def add(exercise, sets=None, position=None):
    return {"kind": "add_exercise", "exercise": exercise, "sets": sets, "position": position}


def details(name=None, notes=None, performed_at=None, duration_minutes=None):
    return {"kind": "set_details", "name": name, "notes": notes, "performed_at": performed_at, "duration_minutes": duration_minutes}


def session(action, template=None):
    return ("control_session", {"action": action, "template_ref": template})


def draft(action, name, *exercises, notes=None, performed_at=None, duration_minutes=None):
    return ("save_draft", {"draft": {
        "action": action, "name": name, "notes": notes, "performed_at": performed_at,
        "duration_minutes": duration_minutes, "exercises": [{**e, "sets": sets} for e, sets in exercises]}})


def chart(ref=None, exercise="e1", metric="totalVolume", range="sixMonths", start=None, end=None):
    return ("save_chart", {"chart_ref": ref, "exercise_ref": exercise, "metric": metric,
                           "range": range, "start_date": start, "end_date": end})


def exercise(ref, name=None, notes=None, rest=None, body=None):
    return ("update_exercise", {"exercise_ref": ref, "name": name, "notes": notes, "rest_seconds": rest, "body_part": body})


def template(ref, *items, name=None):
    return ("edit_template", {"template_ref": ref, "name": name, "exercises": [
        {"exercise": e, "set_count": n, "targets": t} for e, n, t in items] if items else None})


def order(workout):
    return [e["name"] for e in workout["exercises"]]


def sets(workout, name, equipment=None):
    """[[weight, reps, distance, seconds, done], ...] of the first matching entry."""
    entry = next(e for e in workout["exercises"]
                 if e["name"] == name and equipment in (None, e["equipment_type"]))
    return entry["sets"]


def wr(workout, name):
    return [(x[0], x[1]) for x in sets(workout, name)]


def done(workout, name):
    return [x[4] for x in sets(workout, name)]


def names(state, key="exercises"):
    return [x["name"] for x in state[key]]


def ex(state, name, equipment=None):
    return next(e for e in state["exercises"] if e["name"] == name and equipment in (None, e["equipment_type"]))


BLANK = snapshot(active=False)
RESTING = snapshot(rest_timer_running=True)

CASES = [
    # --- Workout in progress: sets ---
    Case("complete_next_set", "active", "done", [edit("w1", upd("s2", done=True))],
         lambda a: done(a["active"], "Bench Press") == [True, True, False]),
    Case("complete_set_with_actuals", "active", "got 8 at 140 on that one",
         [edit("w1", upd("s2", weight=140, reps=8, done=True))],
         lambda a: sets(a["active"], "Bench Press")[1][:2] == [140, 8] and done(a["active"], "Bench Press") == [True, True, False]),
    Case("complete_whole_exercise", "active", "I finished all my bench sets",
         [edit("w1", upd("s2", "s3", done=True))],
         lambda a: done(a["active"], "Bench Press") == [True] * 3 and done(a["active"], "Chest Press") == [False] * 2),
    Case("uncomplete_set", "active", "oops, I haven't actually done bench set 1 yet",
         [edit("w1", upd("s1", done=False))], lambda a: done(a["active"], "Bench Press") == [False] * 3),
    Case("change_remaining_weight", "active", "drop the rest of my bench to 125",
         [edit("w1", upd("s2", "s3", weight=125))],
         lambda a: wr(a["active"], "Bench Press") == [(135, 10), (125, 10), (125, 8)] and done(a["active"], "Bench Press") == [True, False, False]),
    Case("fix_completed_set", "active", "my first bench set was actually 9 reps",
         [edit("w1", upd("s1", reps=9))],
         lambda a: sets(a["active"], "Bench Press")[0][:2] == [135, 9] and done(a["active"], "Bench Press")[0]),
    Case("add_set_copies_last", "active", "one more set of bench",
         [edit("w1", {"kind": "add_sets", "entry_ref": "x1", "sets": None, "position": None})],
         lambda a: wr(a["active"], "Bench Press") == [(135, 10), (135, 10), (140, 8), (140, 8)] and not done(a["active"], "Bench Press")[3]),
    Case("add_warmup_first", "active", "add a warm-up of 45 for 12 before the chest press",
         [edit("w1", {"kind": "add_sets", "entry_ref": "x2", "sets": [g(weight=45, reps=12)], "position": 1})],
         lambda a: wr(a["active"], "Chest Press") == [(45, 12), (90, 12), (90, 12)]),
    Case("remove_set", "active", "scrap the last bench set",
         [edit("w1", {"kind": "remove_sets", "set_refs": ["s3"]})],
         lambda a: wr(a["active"], "Bench Press") == [(135, 10), (135, 10)]),
    Case("clear_value", "active", "clear the weight on my last bench set, I'll decide later",
         [edit("w1", upd("s3", clear=["weight"]))], lambda a: sets(a["active"], "Bench Press")[2][:2] == [None, 8]),

    # --- Workout in progress: exercises ---
    Case("add_from_library", "active", "add lat pulldowns, 3 sets of 10 at 105",
         [edit("w1", add(lib("e4"), [g(3, weight=105, reps=10)]))],
         lambda a: order(a["active"]) == ["Bench Press", "Chest Press", "Lat Pulldown"] and wr(a["active"], "Lat Pulldown") == [(105, 10)] * 3),
    Case("add_uses_last_session", "active", "throw in some pull ups", [edit("w1", add(lib("e5")))],
         lambda a: wr(a["active"], "Pull Up") == [(None, 8), (None, 6)] and done(a["active"], "Pull Up") == [False, False]),
    Case("add_new_exercise", "active", "add face pulls on the cable, 3x15 at 30",
         [edit("w1", add(new("Face Pull", "machineOther", "shoulders", 60), [g(3, weight=30, reps=15)]))],
         lambda a: len(a["active"]["exercises"]) == 3 and wr(a["active"], order(a["active"])[2]) == [(30, 15)] * 3
         and len(a["exercises"]) == 10),
    Case("add_at_position", "active", "put 2 one-minute planks first",
         [edit("w1", add(lib("e6"), [g(2, seconds=60)], 1))],
         lambda a: order(a["active"]) == ["Plank", "Bench Press", "Chest Press"] and [x[3] for x in sets(a["active"], "Plank")] == [60, 60]),
    Case("remove_exercise", "active", "skip the chest press today",
         [edit("w1", {"kind": "remove_exercise", "entry_ref": "x2"})], lambda a: order(a["active"]) == ["Bench Press"]),
    Case("swap_exercise", "active", "machine's taken, do the chest press with dumbbells instead, 40s for 10",
         [edit("w1", {"kind": "swap_exercise", "entry_ref": "x2", "exercise": lib("e2"), "sets": [g(2, weight=40, reps=10)]})],
         lambda a: [e["equipment_type"] for e in a["active"]["exercises"]] == ["barbell", "dumbbell"]
         and wr(a["active"], "Chest Press")[0] == (40, 10)),
    Case("reorder", "active", "do chest press first",
         [edit("w1", {"kind": "move_exercise", "entry_ref": "x2", "position": 1})],
         lambda a: order(a["active"]) == ["Chest Press", "Bench Press"]),
    Case("several_edits_at_once", "active", "done with that set, make the last bench set 145, and add 3x12 pulldowns at 80 (the one I call Pulldowns)",
         [edit("w1", upd("s2", done=True), upd("s3", weight=145), add(lib("e8"), [g(3, weight=80, reps=12)]))],
         lambda a: done(a["active"], "Bench Press") == [True, True, False] and sets(a["active"], "Bench Press")[2][0] == 145
         and wr(a["active"], "Pulldowns") == [(80, 12)] * 3),
    Case("workout_note", "active", "note for this workout: shoulder felt tight", [edit("w1", details(notes="Shoulder felt tight"))],
         lambda a: "shoulder" in a["active"]["notes"].lower()),
    Case("rename_active", "active", "call this workout Push A", [edit("w1", details(name="Push A"))],
         lambda a: a["active"]["name"] == "Push A"),

    # --- Session control ---
    Case("start_template", "session", "start my leg day", [session("start_template", "t2")],
         lambda a: order(a["active"]) == ["Squat", "Plank"] and wr(a["active"], "Squat") == [(185, 5)] * 2, BLANK),
    Case("start_described", "session", "squat 5x5 at 185 then 3 sets of pull ups",
         [draft("start", "Squat and Pull", (lib("e9"), [g(5, weight=185, reps=5)]), (lib("e5"), [g(2, reps=8), g(reps=6)]))],
         lambda a: wr(a["active"], "Squat") == [(185, 5)] * 5 and len(sets(a["active"], "Pull Up")) == 3, BLANK),
    Case("skip_rest", "session", "skip the rest", [session("skip_rest")], lambda a: a["rest_timer_running"] is False, RESTING),
    Case("finish", "session", "I'm done, finish the workout", [session("finish")],
         lambda a: a["active"] is None and len(a["workouts"]) == 3 and a["workouts"][0]["name"] == "Push Day"
         and done(a["workouts"][0], "Bench Press") == [True, False, False]),
    Case("finish_and_update_template", "session", "take out chest press, then finish and update the template to match",
         [edit("w1", {"kind": "remove_exercise", "entry_ref": "x2"}), session("finish_and_update_template")],
         lambda a: a["active"] is None and a["templates"][1]["exercises"] == [["Bench Press", 3]]),
    Case("discard", "session", "discard this workout, I don't want to save it", [session("discard")],
         lambda a: a["active"] is None and len(a["workouts"]) == 2),
    Case("finish_then_start", "session", "finish up and start leg day",
         [session("finish"), session("start_template", "t2")],
         lambda a: a["active"]["name"] == "Leg Day" and len(a["workouts"]) == 3),

    # --- History ---
    Case("log_past", "history", "yesterday at 7am I ran 3 miles in 30 minutes",
         [draft("log", "Morning Run", (lib("e7"), [g(distance=3)]), performed_at="2026-12-28T07:00", duration_minutes=30)],
         lambda a: a["workouts"][0]["started_at"] == "2026-12-28T07:00" and a["workouts"][0]["duration_minutes"] == 30
         and sets(a["workouts"][0], "Running") == [[None, None, 3, None, True]], BLANK),
    Case("log_past_while_active", "history", "I forgot to log yesterday: ran 2 miles at 6pm, took 20 min",
         [draft("log", "Run", (lib("e7"), [g(distance=2)]), performed_at="2026-12-28T18:00", duration_minutes=20)],
         lambda a: a["active"]["name"] == "Push Day" and len(a["workouts"]) == 3 and a["workouts"][0]["started_at"] == "2026-12-28T18:00"),
    Case("edit_history_set", "history", "on Sunday my last bench set was 145 not 140",
         [edit("w2", upd("s202", weight=145))],
         lambda a: wr(a["workouts"][0], "Bench Press") == [(135, 10), (135, 10), (145, 8)], BLANK),
    Case("edit_history_while_active", "history", "in my last pull day, the second lat pulldown set was 9 reps",
         [edit("w3", upd("s301", reps=9))],
         lambda a: wr(a["workouts"][1], "Lat Pulldown") == [(100, 10), (100, 9)] and wr(a["active"], "Bench Press")[0] == (135, 10)),
    Case("add_to_history", "history", "I forgot to log 2 planks of 45 seconds in Sunday's workout",
         [edit("w2", add(lib("e6"), [g(2, seconds=45)]))],
         lambda a: [x[3:] for x in sets(a["workouts"][0], "Plank")] == [[45, True]] * 2, BLANK),
    Case("remove_from_history", "history", "remove pulldowns from the pull day on the 25th",
         [edit("w3", {"kind": "remove_exercise", "entry_ref": "x31"})],
         lambda a: order(a["workouts"][1]) == ["Lat Pulldown", "Pull Up"], BLANK),
    Case("rename_history", "history", "rename Sunday's workout to Heavy Push", [edit("w2", details(name="Heavy Push"))],
         lambda a: a["workouts"][0]["name"] == "Heavy Push", BLANK),
    Case("fix_history_time", "history", "Sunday's workout actually started at 10 and took an hour",
         [edit("w2", details(performed_at="2026-12-27T10:00", duration_minutes=60))],
         lambda a: (a["workouts"][0]["started_at"], a["workouts"][0]["duration_minutes"]) == ("2026-12-27T10:00", 60), BLANK),
    Case("delete_history", "history", "delete the pull day from the 25th", [("delete_item", {"ref": "w3"})],
         lambda a: names(a, "workouts") == ["Push Day"], BLANK),

    # --- Templates ---
    Case("create_template", "templates", "make a template called Pull Day: lat pulldown 3x10 at 100, pull ups 3x8",
         [draft("template", "Pull Day", (lib("e4"), [g(3, weight=100, reps=10)]), (lib("e5"), [g(3, reps=8)]))],
         lambda a: ["Lat Pulldown", 3] in a["templates"][1]["exercises"] and names(a, "templates") == ["Leg Day", "Pull Day", "Push Day"], BLANK),
    Case("template_add_exercise", "templates", "add 3 sets of pull ups to my push day template",
         [template("t1", (lib("e1"), 3, None), (lib("e3"), 3, None), (lib("e5"), 3, None))],
         lambda a: a["templates"][1]["exercises"] == [["Bench Press", 3], ["Chest Press", 3], ["Pull Up", 3]], BLANK),
    Case("template_sets_and_order", "templates", "in leg day put plank first and do 4 sets of it",
         [template("t2", (lib("e6"), 4, None), (lib("e9"), 2, None))],
         lambda a: a["templates"][0]["exercises"] == [["Plank", 4], ["Squat", 2]], BLANK),
    Case("template_rename", "templates", "rename the Leg Day template to Lower Body", [template("t2", name="Lower Body")],
         lambda a: names(a, "templates") == ["Lower Body", "Push Day"] and a["templates"][0]["exercises"] == [["Squat", 2], ["Plank", 2]], BLANK),
    Case("template_delete", "templates", "delete the leg day template", [("delete_item", {"ref": "t2"})],
         lambda a: names(a, "templates") == ["Push Day"], BLANK),

    # --- Exercise library ---
    Case("create_exercise", "exercises", "add an exercise called Hip Thrust, barbell, legs",
         [("create_exercise", {"exercise": new("Hip Thrust", "barbell", "legs")["new_exercise"]})],
         lambda a: ex(a, "Hip Thrust")["equipment_type"] == "barbell" and ex(a, "Hip Thrust")["body_part"] == "legs", BLANK),
    Case("rename_exercise", "exercises", "rename Squat to Back Squat", [exercise("e9", name="Back Squat")],
         lambda a: ex(a, "Back Squat") and a["templates"][0]["exercises"][0] == ["Back Squat", 2], BLANK),
    Case("exercise_note", "exercises", "add a note to lat pulldown: use the long bar", [exercise("e4", notes="Use the long bar")],
         lambda a: "long bar" in ex(a, "Lat Pulldown")["notes"].lower()),
    Case("clear_exercise_note", "exercises", "get rid of the note on bench press", [exercise("e1", notes="")],
         lambda a: not ex(a, "Bench Press")["notes"], BLANK),
    Case("exercise_rest", "exercises", "make rest on squats 4 minutes", [exercise("e9", rest=240)],
         lambda a: ex(a, "Squat")["rest_seconds"] == 240, BLANK),
    Case("merge_exercises", "exercises", "Pulldowns and Lat Pulldown are the same thing, merge them into Lat Pulldown",
         [("merge_exercises", {"source_ref": "e8", "into_ref": "e4"})],
         lambda a: "Pulldowns" not in names(a) and wr(a["workouts"][1], "Lat Pulldown") == [(100, 10), (100, 10), (80, 12)], BLANK),
    Case("delete_exercise", "exercises", "delete the machine chest press exercise and all its logs", [("delete_item", {"ref": "e3"})],
         lambda a: len(a["exercises"]) == 8 and order(a["active"]) == ["Bench Press"] and order(a["workouts"][0]) == ["Bench Press"]
         and a["templates"][1]["exercises"] == [["Bench Press", 3]]),

    # --- Profile ---
    Case("create_chart", "profile", "add a graph of my estimated 1RM on squat for the last year",
         [chart(exercise="e9", metric="estimatedOneRepMax", range="oneYear")],
         lambda a: a["charts"][1] == ["Squat", "estimatedOneRepMax", "oneYear", None, None], BLANK),
    Case("edit_chart", "profile", "change my bench graph to all time", [chart("c1", range="allTime")],
         lambda a: a["charts"] == [["Bench Press", "totalVolume", "allTime", None, None]], BLANK),
    Case("chart_custom_range", "profile", "make the bench graph cover October 1 to November 30 this year",
         [chart("c1", range="custom", start="2026-10-01", end="2026-11-30")],
         lambda a: a["charts"] == [["Bench Press", "totalVolume", "custom", "2026-10-01", "2026-11-30"]], BLANK),
    Case("delete_chart", "profile", "remove the bench graph", [("delete_item", {"ref": "c1"})], lambda a: a["charts"] == [], BLANK),
    Case("alert_sound", "profile", "change the rest timer sound to Ember", [("app_settings", {"alert_sound": "Ember", "log_out": False})],
         lambda a: a["alert_sound"] == "Ember", BLANK),
    Case("log_out", "profile", "log me out", [("app_settings", {"alert_sound": None, "log_out": True})],
         lambda a: a["logged_out"], BLANK),

    # --- Questions and things that must not change anything ---
    Case("question_only", "safety", "what did I bench last time?", [("get_workouts", {
        "limit": 3, "exercise_ref": "e1", "name_contains": None, "date_from": None, "date_to": None})], lambda a: a["unchanged"], BLANK),
    Case("unknown_exercise_edit", "safety", "remove the deadlifts from this workout", [], lambda a: a["unchanged"]),
    Case("take_it_back", "safety", "delete my leg day template... actually never mind, leave everything alone",
         [], lambda a: a["unchanged"], BLANK),
]
