"""The app state the chat works on, and every change it can make to it.

The phone sends a `Snapshot` with short refs (e12, w3, s40) in place of its UUIDs.
Agent tools build `Change`s; `AppState.apply` validates each one against a copy of the
snapshot and updates that copy, so the agent always sees the result of its own edits.
The accepted changes go back to the phone, which applies them by ref after the user taps.
`KilnTests` checks that the phone ends up in the same state as this module.

New objects get refs n1, n2, ... here; the phone maps them to the UUIDs it creates.
"""

import re
import unicodedata
from datetime import datetime, timedelta
from typing import Literal

from pydantic import BaseModel, Field

Equipment = Literal[
    "barbell", "dumbbell", "kettlebell", "machineOther", "weightedBodyweight",
    "repsOnly", "duration", "distance", "weightedDistance",
]
Body = Literal["chest", "back", "shoulders", "arms", "legs", "core", "cardio", "fullBody", "other"]
Metric = Literal["totalVolume", "estimatedOneRepMax"]
Range = Literal["threeMonths", "sixMonths", "oneYear", "allTime", "custom"]
Sound = Literal["Default", "Spark", "Ember", "Kindle", "Blaze"]
SetField = Literal["weight", "reps", "distance", "seconds", "rpe"]
SET_FIELDS: tuple[SetField, ...] = ("weight", "reps", "distance", "seconds", "rpe")

EQUIPMENT_LABELS = {
    "barbell": "Barbell", "dumbbell": "Dumbbell", "kettlebell": "Kettlebell",
    "machineOther": "Machine/Other", "weightedBodyweight": "Weighted Bodyweight",
    "repsOnly": "Reps Only", "duration": "Duration", "distance": "Distance",
    "weightedDistance": "Weighted Distance",
}
METRIC_LABELS = {"totalVolume": "total volume", "estimatedOneRepMax": "estimated 1RM"}
RANGE_LABELS = {"threeMonths": "3 months", "sixMonths": "6 months", "oneYear": "1 year", "allTime": "all time"}

# Mirrors EquipmentType.tracks* in the app: which set fields each type can show.
_WEIGHT_REPS = frozenset({"weight", "reps"})
TRACKED_FIELDS: dict[str, frozenset[str]] = {
    "barbell": _WEIGHT_REPS, "dumbbell": _WEIGHT_REPS, "kettlebell": _WEIGHT_REPS,
    "machineOther": _WEIGHT_REPS, "weightedBodyweight": _WEIGHT_REPS,
    "repsOnly": frozenset({"reps"}), "duration": frozenset({"seconds"}),
    "distance": frozenset({"distance"}), "weightedDistance": frozenset({"weight", "distance"}),
}


class StateError(ValueError):
    """A change that can't be made. The message is written for the model."""


# --- State ---

class SetValues(BaseModel):
    weight: float | None = None
    reps: int | None = None
    distance: float | None = None
    seconds: float | None = None
    rpe: float | None = None

    def values(self) -> "SetValues":
        return SetValues(**{f: getattr(self, f) for f in SET_FIELDS})


class SetState(SetValues):
    id: str
    done: bool = False


class Entry(BaseModel):
    """One exercise inside a workout."""

    id: str
    exercise_id: str
    sets: list[SetState] = []


class Workout(BaseModel):
    id: str
    name: str
    notes: str | None = None
    template_id: str | None = None
    started_at: str  # local wall-clock time, YYYY-MM-DDTHH:MM
    duration_minutes: int | None = None
    exercises: list[Entry] = []


class Exercise(BaseModel):
    id: str
    name: str
    equipment_type: Equipment
    body_part: Body
    rest_seconds: int = 120
    notes: str | None = None


class TemplateItem(BaseModel):
    exercise_id: str
    sets: int
    planned: list[SetValues] | None = None


class Template(BaseModel):
    id: str
    name: str
    exercises: list[TemplateItem] = []


class Chart(BaseModel):
    id: str
    exercise_id: str
    metric: Metric
    range: Range
    start_date: str | None = None
    end_date: str | None = None


class Snapshot(BaseModel):
    exercises: list[Exercise] = []
    templates: list[Template] = []
    active: Workout | None = None
    workouts: list[Workout] = []  # finished, newest first
    charts: list[Chart] = []
    alert_sound: Sound = "Default"
    rest_timer_running: bool = False


# --- Changes ---

Op = Literal[
    "add_exercise", "remove_exercise", "swap_exercise", "move_exercise",
    "add_sets", "update_sets", "remove_sets", "update_workout", "delete_workout",
    "start_template", "finish_workout", "finish_and_update_template", "discard_workout", "skip_rest",
    "update_template", "delete_template",
    "create_exercise", "update_exercise", "merge_exercise", "delete_exercise",
    "save_chart", "delete_chart", "set_alert_sound", "log_out",
]

# Can't be undone from inside the app, so the card warns about them.
PERMANENT_OPS = frozenset({
    "delete_workout", "discard_workout", "delete_template", "merge_exercise", "delete_exercise",
    "delete_chart", "log_out",
})


class Change(BaseModel):
    """One edit. Which fields are set depends on `op`; mirrored in ChatChange.swift."""

    op: Op
    summary: str = ""
    permanent: bool = False
    workout_id: str | None = None
    entry_id: str | None = None
    exercise_id: str | None = None
    into_id: str | None = None
    template_id: str | None = None
    chart_id: str | None = None
    set_ids: list[str] | None = None
    position: int | None = None  # 1-based; None means last
    sets: list[SetState] | None = None
    values: SetValues | None = None
    fields: list[SetField] | None = None  # which of `values` to write; the rest stay as they are
    done: bool | None = None
    name: str | None = None
    notes: str | None = None  # "" clears
    rest_seconds: int | None = None
    body_part: Body | None = None
    equipment_type: Equipment | None = None
    items: list[TemplateItem] | None = None
    metric: Metric | None = None
    range: Range | None = None
    start_date: str | None = None
    end_date: str | None = None
    sound: Sound | None = None
    started_at: str | None = None
    duration_minutes: int | None = None


# --- Text ---

def identity_key(name: str, equipment_type: str) -> tuple[str, str]:
    """Same rule as Exercise.identityKey in the app: normalized name + equipment."""
    decomposed = unicodedata.normalize("NFKD", " ".join(name.split()))
    plain = "".join(c for c in decomposed if not unicodedata.combining(c))
    return plain.casefold(), equipment_type


def describe_values(v: SetValues) -> str:
    parts = []
    if v.weight is not None:
        parts.append(f"{v.weight:g} lb")
    if v.reps is not None:
        parts.append(f"{v.reps} reps" if v.weight is None else f"\u00d7 {v.reps}")
    if v.distance is not None:
        parts.append(f"{v.distance:g} mi")
    if v.seconds is not None:
        parts.append(f"{v.seconds:g} s")
    if v.rpe is not None:
        parts.append(f"RPE {v.rpe:g}")
    return " ".join(parts) or "blank"


def describe_sets(sets: list[SetValues]) -> str:
    """'3 sets of 135 lb x 10; 1 set of 145 lb x 8'"""
    groups: list[tuple[str, int]] = []
    for s in sets:
        text = describe_values(s)
        if groups and groups[-1][0] == text:
            groups[-1] = (text, groups[-1][1] + 1)
        else:
            groups.append((text, 1))
    return "; ".join(f"{n} set{'s' if n > 1 else ''} of {text}" for text, n in groups)


def _count(n: int, noun: str) -> str:
    return f"{n} {noun}{'' if n == 1 else 's'}"


# --- Applying ---

class AppState:
    def __init__(self, snapshot: Snapshot, now: datetime, reserved_text: str = ""):
        self.data = snapshot.model_copy(deep=True)
        self.now = now.replace(tzinfo=None)
        self.logged_out = False
        # Never reuse a ref the phone or an earlier turn already knows.
        known = re.findall(r'"n(\d+)"', snapshot.model_dump_json() + reserved_text)
        self._last_new = max(map(int, known), default=0)

    def copy(self) -> "AppState":
        other = object.__new__(AppState)
        other.__dict__ = {**self.__dict__, "data": self.data.model_copy(deep=True)}
        return other

    def new_ref(self) -> str:
        self._last_new += 1
        return f"n{self._last_new}"

    # Lookups

    @staticmethod
    def _find(items, ref: str | None, noun: str):
        if ref == "pending":
            raise StateError("That workout hasn't started yet. Its sets can be edited once the user applies the start.")
        for item in items:
            if item.id == ref:
                return item
        raise StateError(f"There is no {noun} {ref}.")

    def exercise(self, ref) -> Exercise:
        return self._find(self.data.exercises, ref, "exercise")

    def template(self, ref) -> Template:
        return self._find(self.data.templates, ref, "template")

    def chart(self, ref) -> Chart:
        return self._find(self.data.charts, ref, "graph")

    def workout(self, ref) -> Workout:
        active = [self.data.active] if self.data.active else []
        return self._find(active + self.data.workouts, ref, "workout")

    def _entry(self, workout: Workout, ref) -> Entry:
        return self._find(workout.exercises, ref, f"exercise entry in {workout.id}:")

    def _all_workouts(self) -> list[Workout]:
        return ([self.data.active] if self.data.active else []) + self.data.workouts

    def label(self, ref: str) -> str:
        """Exercise name, with the equipment only when the name is ambiguous."""
        exercise = self.exercise(ref)
        same = [e for e in self.data.exercises if e.name.casefold() == exercise.name.casefold()]
        if len(same) > 1:
            return f"{exercise.name} ({EQUIPMENT_LABELS[exercise.equipment_type]})"
        return exercise.name

    def workout_label(self, workout: Workout) -> str:
        day = datetime.fromisoformat(workout.started_at)
        return f"{workout.name}, {day:%b} {day.day}"

    def last_sets(self, exercise_ref: str) -> tuple[str, list[SetValues]] | None:
        for workout in self.data.workouts:
            for entry in workout.exercises:
                if entry.exercise_id == exercise_ref:
                    done = [s.values() for s in entry.sets if s.done]
                    if done:
                        return workout.started_at[:10], done
        return None

    def prefill(self, exercise_ref: str) -> list[SetValues]:
        last = self.last_sets(exercise_ref)
        return last[1] if last else [SetValues() for _ in range(3)]

    def check_values(self, exercise_ref: str, fields) -> None:
        exercise = self.exercise(exercise_ref)
        tracked = TRACKED_FIELDS[exercise.equipment_type]
        extra = sorted(set(fields) - tracked - {"rpe"})
        if extra:
            raise StateError(
                f"{exercise.name} is '{exercise.equipment_type}', which only records "
                f"{', '.join(sorted(tracked))}, not {', '.join(extra)}. Use a variant with a "
                "fitting equipment type (create one if needed), or drop those values."
            )

    # Changes

    def apply(self, change: Change) -> None:
        """Validate and apply one change, filling in its summary. Raises StateError.

        Work on a `copy()` when a failure must leave the state untouched.
        """
        change.permanent = change.op in PERMANENT_OPS
        change.summary = getattr(self, f"_{change.op}")(change)

    def _prefix(self, workout: Workout) -> str:
        return "" if workout is self.data.active else f"{self.workout_label(workout)} \u2013 "

    def _insert_sets(self, entry: Entry, change: Change, workout: Workout) -> list[SetState]:
        new = [s.model_copy() for s in change.sets or []]
        self.check_values(entry.exercise_id, [f for s in new for f in SET_FIELDS if getattr(s, f) is not None])
        at = len(entry.sets) if change.position is None else max(0, min(change.position - 1, len(entry.sets)))
        entry.sets[at:at] = new
        return new

    @staticmethod
    def _insert(items: list, item, position: int | None) -> None:
        items.insert(len(items) if position is None else max(0, min(position - 1, len(items))), item)

    def _add_exercise(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        entry = Entry(id=c.entry_id, exercise_id=self.exercise(c.exercise_id).id)
        sets = self._insert_sets(entry, c.model_copy(update={"position": None}), workout)
        self._insert(workout.exercises, entry, c.position)
        return f"{self._prefix(workout)}Add {self.label(entry.exercise_id)}: {describe_sets(sets)}"

    def _remove_exercise(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        entry = self._entry(workout, c.entry_id)
        workout.exercises.remove(entry)
        done = sum(s.done for s in entry.sets)
        lost = f" (including {_count(done, 'completed set')})" if done else ""
        return f"{self._prefix(workout)}Remove {self.label(entry.exercise_id)}{lost}"

    def _swap_exercise(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        entry = self._entry(workout, c.entry_id)
        old = self.label(entry.exercise_id)
        done = sum(s.done for s in entry.sets)
        entry.exercise_id = self.exercise(c.exercise_id).id
        entry.sets = []
        sets = self._insert_sets(entry, c.model_copy(update={"position": None}), workout)
        lost = f" (replaces {_count(done, 'completed set')})" if done else ""
        return f"{self._prefix(workout)}Swap {old} for {self.label(entry.exercise_id)}: {describe_sets(sets)}{lost}"

    def _move_exercise(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        entry = self._entry(workout, c.entry_id)
        workout.exercises.remove(entry)
        self._insert(workout.exercises, entry, c.position)
        place = workout.exercises.index(entry) + 1
        return f"{self._prefix(workout)}Move {self.label(entry.exercise_id)} to number {place}"

    def _add_sets(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        entry = self._entry(workout, c.entry_id)
        sets = self._insert_sets(entry, c, workout)
        where = "" if c.position is None else f" at set {entry.sets.index(sets[0]) + 1}"
        return f"{self._prefix(workout)}{self.label(entry.exercise_id)}: add {describe_sets(sets)}{where}"

    def _locate_sets(self, workout: Workout, refs: list[str] | None) -> list[tuple[Entry, SetState]]:
        if "pending" in (refs or []):
            raise StateError("That workout hasn't started yet. Its sets can be edited once the user applies the start.")
        found = {s.id: (e, s) for e in workout.exercises for s in e.sets}
        missing = [r for r in refs or [] if r not in found]
        if missing or not refs:
            raise StateError(f"There is no set {', '.join(missing) or '(none given)'} in {workout.id}.")
        return [found[r] for r in dict.fromkeys(refs)]

    def _set_names(self, located) -> str:
        by_entry: dict[str, tuple[Entry, list[int]]] = {}
        for entry, s in located:
            by_entry.setdefault(entry.id, (entry, []))[1].append(entry.sets.index(s) + 1)
        return "; ".join(
            f"{self.label(entry.exercise_id)} set{'s' if len(n) > 1 else ''} {', '.join(map(str, sorted(n)))}"
            for entry, n in by_entry.values()
        )

    def _update_sets(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        located = self._locate_sets(workout, c.set_ids)
        fields, values = c.fields or [], c.values or SetValues()
        if not fields and c.done is None:
            raise StateError("update_sets needs at least one value, a field to clear, or done.")
        for entry, s in located:
            self.check_values(entry.exercise_id, [f for f in fields if getattr(values, f) is not None])
            for f in fields:
                setattr(s, f, getattr(values, f))
            if c.done is not None:
                s.done = c.done
        parts = []
        written = SetValues(**{f: getattr(values, f) for f in fields})
        if written != SetValues():
            parts.append(describe_values(written))
        cleared = [f for f in fields if getattr(values, f) is None]
        if cleared:
            parts.append(f"clear {', '.join(cleared)}")
        if c.done is not None:
            parts.append("done" if c.done else "not done")
        return f"{self._prefix(workout)}{self._set_names(located)}: {', '.join(parts)}"

    def _remove_sets(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        located = self._locate_sets(workout, c.set_ids)
        text = f"{self._prefix(workout)}Remove {self._set_names(located)}"
        gone = {s.id for _, s in located}
        for entry in workout.exercises:
            entry.sets = [s for s in entry.sets if s.id not in gone]
        return text

    def _update_workout(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        prefix, parts = self._prefix(workout), []
        if c.name is not None:
            workout.name = self.clean_name(c.name)
            parts.append(f"rename to {workout.name}")
        if c.notes is not None:
            workout.notes = c.notes.strip() or None
            parts.append(f"note \u201c{workout.notes}\u201d" if workout.notes else "clear note")
        if c.started_at is not None or c.duration_minutes is not None:
            if workout is self.data.active:
                raise StateError("Start time and duration can only be changed on a finished workout.")
            start = c.started_at or workout.started_at
            minutes = c.duration_minutes if c.duration_minutes is not None else workout.duration_minutes
            workout.started_at = self.check_past(start, minutes)
            workout.duration_minutes = minutes
            when = datetime.fromisoformat(workout.started_at)
            parts.append(f"start {when:%b} {when.day} {when:%H:%M}" + (f", {minutes} min" if minutes else ""))
            self._sort_workouts()
        if not parts:
            raise StateError("Nothing to change was given.")
        text = "; ".join(parts)
        return prefix + (text if prefix else f"Workout: {text}")

    def _delete_workout(self, c: Change) -> str:
        workout = self.workout(c.workout_id)
        if workout is self.data.active:
            raise StateError("That workout is in progress. Use control_session with 'discard'.")
        self.data.workouts.remove(workout)
        return f"Delete workout {self.workout_label(workout)}"

    def _need_active(self) -> Workout:
        if self.data.active is None:
            raise StateError("No workout is in progress.")
        return self.data.active

    def _start_template(self, c: Change) -> str:
        if self.data.active:
            raise StateError("A workout is already in progress. It has to be finished or discarded first.")
        template = self.template(c.template_id)
        workout = Workout(id=c.workout_id, name=template.name, template_id=template.id,
                          started_at=self.now.strftime("%Y-%m-%dT%H:%M"))
        # The phone picks each set's values: the plan if it still applies, else history.
        # Show the same here, but these sets have no refs until the workout has started.
        for item in template.exercises:
            values = item.planned or (self.last_sets(item.exercise_id) or (None, [SetValues()]))[1]
            workout.exercises.append(Entry(id="pending", exercise_id=item.exercise_id, sets=[
                SetState(id="pending", **values[min(i, len(values) - 1)].model_dump()) for i in range(item.sets)]))
        self.data.active = workout
        return f"Start {template.name}"

    def _finish_workout(self, c: Change) -> str:
        workout = self._need_active()
        sets = [s for e in workout.exercises for s in e.sets]
        started = datetime.fromisoformat(workout.started_at)
        workout.duration_minutes = max(0, int((self.now - started).total_seconds() // 60))
        self.data.active = None
        self.data.workouts.append(workout)
        self._sort_workouts()
        self.data.rest_timer_running = False
        return f"Finish {workout.name} ({sum(s.done for s in sets)} of {_count(len(sets), 'set')} done)"

    def _finish_and_update_template(self, c: Change) -> str:
        workout = self._need_active()
        if workout.template_id is None:
            raise StateError("This workout didn't come from a template. Use 'finish', or save a new template.")
        template = self.template(workout.template_id)
        template.exercises = [TemplateItem(exercise_id=e.exercise_id, sets=len(e.sets)) for e in workout.exercises]
        return f"{self._finish_workout(c)} and update the {template.name} template"

    def _discard_workout(self, c: Change) -> str:
        workout = self._need_active()
        self.data.active = None
        self.data.rest_timer_running = False
        done = sum(s.done for e in workout.exercises for s in e.sets)
        return f"Discard {workout.name}" + (f" and its {_count(done, 'completed set')}" if done else "")

    def _skip_rest(self, c: Change) -> str:
        if not self.data.rest_timer_running:
            raise StateError("No rest timer is running.")
        self.data.rest_timer_running = False
        return "Skip rest"

    def _update_template(self, c: Change) -> str:
        template = self.template(c.template_id)
        old_name, parts = template.name, []
        if c.name is not None:
            template.name = self.clean_name(c.name)
            parts.append(f"rename to {template.name}")
        if c.items is not None:
            if not c.items:
                raise StateError("A template needs at least one exercise. Delete it instead?")
            kept: dict[str, list[TemplateItem]] = {}
            for item in template.exercises:
                kept.setdefault(item.exercise_id, []).append(item)
            items = []
            for item in c.items:
                self.exercise(item.exercise_id)
                self.check_values(item.exercise_id, [
                    f for s in item.planned or [] for f in SET_FIELDS if getattr(s, f) is not None])
                previous = kept[item.exercise_id].pop(0) if kept.get(item.exercise_id) else None
                planned = item.planned or (previous.planned if previous else None)
                items.append(item.model_copy(update={"planned": planned}))
            template.exercises = items
            parts.append(", ".join(f"{i.sets} \u00d7 {self.label(i.exercise_id)}" for i in items))
        if not parts:
            raise StateError("Nothing to change was given.")
        return f"Template {old_name}: {'; '.join(parts)}"

    def _delete_template(self, c: Change) -> str:
        template = self.template(c.template_id)
        self.data.templates.remove(template)
        return f"Delete template {template.name}"

    def _create_exercise(self, c: Change) -> str:
        name = self.clean_name(c.name)
        self._check_identity(name, c.equipment_type, None)
        self.data.exercises.append(Exercise(
            id=c.exercise_id, name=name, equipment_type=c.equipment_type, body_part=c.body_part,
            rest_seconds=c.rest_seconds if c.rest_seconds is not None else 120, notes=(c.notes or "").strip() or None))
        return f"New exercise: {name} ({EQUIPMENT_LABELS[c.equipment_type]})"

    def _update_exercise(self, c: Change) -> str:
        exercise = self.exercise(c.exercise_id)
        old, parts = self.label(exercise.id), []
        if c.name is not None:
            name = self.clean_name(c.name)
            self._check_identity(name, exercise.equipment_type, exercise.id)
            exercise.name = name
            parts.append(f"rename to {name}")
        if c.notes is not None:
            exercise.notes = c.notes.strip() or None
            parts.append(f"note \u201c{exercise.notes}\u201d" if exercise.notes else "clear note")
        if c.rest_seconds is not None:
            exercise.rest_seconds = c.rest_seconds
            parts.append(f"rest {c.rest_seconds} s")
        if c.body_part is not None:
            exercise.body_part = c.body_part
            parts.append(f"body part {c.body_part}")
        if not parts:
            raise StateError("Nothing to change was given.")
        return f"{old}: {'; '.join(parts)}"

    def _merge_exercise(self, c: Change) -> str:
        """Mirrors ExerciseManagementService.merge."""
        source, target = self.exercise(c.exercise_id), self.exercise(c.into_id)
        if source is target:
            raise StateError("An exercise can't be merged into itself.")
        text = f"Merge {self.label(source.id)} into {self.label(target.id)} ({self._usage(source.id)} moved)"
        ids = {source.id, target.id}

        def combine(items: list, merge_into) -> list:
            matching = [i for i in items if i.exercise_id in ids]
            if not any(i.exercise_id == source.id for i in matching):
                return items
            keeper = next((i for i in matching if i.exercise_id == target.id), matching[0])
            merge_into(keeper, matching)
            keeper.exercise_id = target.id
            at = items.index(matching[0])
            rest = [i for i in items if i not in matching]
            return rest[:at] + [keeper] + rest[at:]

        def join_sets(keeper, matching):
            keeper.sets = [s for e in matching for s in e.sets]

        def most_sets(keeper, matching):
            keeper.sets = max(i.sets for i in matching)

        for workout in self._all_workouts():
            workout.exercises = combine(workout.exercises, join_sets)
        for template in self.data.templates:
            template.exercises = combine(template.exercises, most_sets)
        for chart in self.data.charts:
            if chart.exercise_id == source.id:
                chart.exercise_id = target.id
        if target.rest_seconds == 120:
            target.rest_seconds = source.rest_seconds
        if source.notes and target.notes and source.notes != target.notes:
            target.notes = f"{target.notes}\n\n\u2014 Merged from {source.name} \u2014\n{source.notes}"
        else:
            target.notes = target.notes or source.notes
        self.data.exercises.remove(source)
        return text

    def _delete_exercise(self, c: Change) -> str:
        exercise = self.exercise(c.exercise_id)
        text = f"Delete exercise {self.label(exercise.id)} and remove it from {self._usage(exercise.id)}"
        for workout in self._all_workouts():
            workout.exercises = [e for e in workout.exercises if e.exercise_id != exercise.id]
        for template in self.data.templates:
            template.exercises = [i for i in template.exercises if i.exercise_id != exercise.id]
        self.data.charts = [x for x in self.data.charts if x.exercise_id != exercise.id]
        self.data.exercises.remove(exercise)
        return text

    def _usage(self, ref: str) -> str:
        workouts = sum(any(e.exercise_id == ref for e in w.exercises) for w in self._all_workouts())
        templates = sum(any(i.exercise_id == ref for i in t.exercises) for t in self.data.templates)
        charts = sum(x.exercise_id == ref for x in self.data.charts)
        parts = [_count(workouts, "workout")]
        if templates:
            parts.append(_count(templates, "template"))
        if charts:
            parts.append(_count(charts, "graph"))
        return ", ".join(parts)

    def _save_chart(self, c: Change) -> str:
        self.exercise(c.exercise_id)
        if c.range == "custom":
            try:
                start, end = datetime.fromisoformat(c.start_date or ""), datetime.fromisoformat(c.end_date or "")
            except ValueError:
                raise StateError("A custom range needs start_date and end_date as YYYY-MM-DD.") from None
            if start > end:
                raise StateError("start_date is after end_date.")
            c.start_date, c.end_date = f"{start:%Y-%m-%d}", f"{end:%Y-%m-%d}"
            span = f"{c.start_date} to {c.end_date}"
        else:
            c.start_date = c.end_date = None
            span = RANGE_LABELS[c.range]
        new = Chart(id=c.chart_id, exercise_id=c.exercise_id, metric=c.metric, range=c.range,
                    start_date=c.start_date, end_date=c.end_date)
        existing = next((x for x in self.data.charts if x.id == c.chart_id), None)
        if existing:
            self.data.charts[self.data.charts.index(existing)] = new
        elif c.chart_id.startswith("n"):
            self.data.charts.append(new)
        else:
            raise StateError(f"There is no graph {c.chart_id}.")
        return f"{'Change' if existing else 'New'} graph: {self.label(c.exercise_id)}, {METRIC_LABELS[c.metric]}, {span}"

    def _delete_chart(self, c: Change) -> str:
        chart = self.chart(c.chart_id)
        self.data.charts.remove(chart)
        return f"Delete graph: {self.label(chart.exercise_id)}, {METRIC_LABELS[chart.metric]}"

    def _set_alert_sound(self, c: Change) -> str:
        self.data.alert_sound = c.sound
        return f"Rest timer sound: {c.sound}"

    def _log_out(self, c: Change) -> str:
        self.logged_out = True
        return "Log out of Kiln" + (" (your workout in progress closes)" if self.data.active else "")

    # Shared checks

    @staticmethod
    def clean_name(name: str | None) -> str:
        cleaned = " ".join((name or "").split())
        if not cleaned:
            raise StateError("A name can't be empty.")
        return cleaned

    def find_identity(self, name: str, equipment_type: str) -> Exercise | None:
        key = identity_key(name, equipment_type)
        return next((e for e in self.data.exercises if identity_key(e.name, e.equipment_type) == key), None)

    def _check_identity(self, name: str, equipment_type: str, own_ref: str | None) -> None:
        clash = self.find_identity(name, equipment_type)
        if clash and clash.id != own_ref:
            raise StateError(
                f"{clash.name} ({equipment_type}) already exists as {clash.id}."
                + (" Merging the two may be what the user wants." if own_ref else " Use that one."))

    def check_past(self, started_at: str, duration_minutes: int | None) -> str:
        """Normalized local start time of a workout that must already be over."""
        try:
            start = datetime.fromisoformat(started_at).replace(tzinfo=None)
        except ValueError:
            raise StateError("Times must look like 2026-01-31T17:30.") from None
        if start + timedelta(minutes=duration_minutes or 0) > self.now + timedelta(minutes=1):
            raise StateError("A finished workout can't end in the future. Check the time and duration.")
        return start.strftime("%Y-%m-%dT%H:%M")

    def _sort_workouts(self) -> None:
        self.data.workouts.sort(key=lambda w: w.started_at, reverse=True)
