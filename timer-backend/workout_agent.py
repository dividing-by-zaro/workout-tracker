"""Kiln's chat agent, built on the OpenAI Agents SDK.

It can do anything the user can do in the app, but it never does it directly: the
phone owns all workout data. Each turn the phone sends a snapshot; the agent's tools
collect a draft (a whole new workout or template) and changes (edits to what exists);
the phone previews both and applies them when the user taps. State rules live in
workout_state.py; this module holds the tools, the prompt and the wire format.
"""

import json
import os
from dataclasses import dataclass, field
from datetime import datetime
from typing import Annotated, Literal

from agents import Agent, ModelSettings, RunConfig, RunContextWrapper, Runner, function_tool
from openai.types.shared import Reasoning
from pydantic import BaseModel, Field

from workout_state import (
    SET_FIELDS, AppState, Body, Change, Equipment, Metric, Range, SetField, SetState, SetValues,
    Snapshot, Sound, StateError, TemplateItem, Workout, describe_sets, describe_values,
)

DEFAULT_MODEL = "gpt-6.2-sol"
MAX_TURNS = 14
MAX_TOTAL_SETS = 150


# --- Wire format shared with the app ---

class ChatMessage(BaseModel):
    # "event" is something that happened in the app, such as the user applying a draft.
    role: Literal["user", "assistant", "event"]
    content: str = Field(min_length=1, max_length=8000)


class DraftExercise(BaseModel):
    exercise_id: str | None  # None means the app must create it
    name: str
    equipment_type: Equipment
    body_part: Body
    rest_seconds: int | None = None
    notes: str | None = None
    sets: list[SetValues]


class WorkoutDraft(BaseModel):
    action: Literal["start", "log", "template"]
    name: str
    notes: str | None = None
    performed_at: str | None = None
    duration_minutes: int | None = None
    exercises: list[DraftExercise]


class ChatRequest(BaseModel):
    messages: list[ChatMessage] = Field(min_length=1, max_length=60)
    snapshot: Snapshot  # required, so an outdated app gets an error instead of an empty library
    draft: WorkoutDraft | None = None
    changes: list[Change] = Field(default=[], max_length=300)
    local_time: datetime


class ChatResponse(BaseModel):
    reply: str
    draft: WorkoutDraft | None = None
    changes: list[Change] = []


# --- What the model fills in ---

class SetGroupInput(BaseModel):
    """One or more identical sets in a row."""

    count: int = Field(ge=1, le=30, description="How many identical sets")
    weight: float | None = Field(description="Pounds. Negative means assistance.")
    reps: int | None = Field(ge=0, le=2000)
    distance: float | None = Field(ge=0, description="Miles")
    seconds: float | None = Field(ge=0)
    rpe: float | None = Field(ge=1, le=10)


class NewExerciseInput(BaseModel):
    name: str = Field(description="Title Case, without the equipment in the name")
    equipment_type: Equipment
    body_part: Body
    rest_seconds: int = Field(ge=0, le=900, description="Rest between sets; 120 is the usual default")
    notes: str | None


class ExerciseInput(BaseModel):
    """Set exactly one of the two."""

    exercise_ref: str | None = Field(description="Library ref such as e12")
    new_exercise: NewExerciseInput | None = Field(description="Only if the library has no match")


class DraftExerciseInput(ExerciseInput):
    sets: list[SetGroupInput]


class DraftInput(BaseModel):
    action: Literal["start", "log", "template"]
    name: str = Field(description="Short workout or template name")
    notes: str | None
    performed_at: str | None = Field(description="Only with 'log': local start time as YYYY-MM-DDTHH:MM")
    duration_minutes: int | None = Field(ge=1, le=1440, description="Only with 'log'")
    exercises: list[DraftExerciseInput]


class UpdateSets(BaseModel):
    """Change or tick off existing sets. Null means leave as it is."""

    kind: Literal["update_sets"]
    set_refs: list[str]
    weight: float | None
    reps: int | None = Field(ge=0, le=2000)
    distance: float | None = Field(ge=0)
    seconds: float | None = Field(ge=0)
    rpe: float | None = Field(ge=1, le=10)
    clear: list[SetField] = Field(description="Values to blank out")
    done: bool | None = Field(description="true ticks the sets off, false unticks them")


class AddSets(BaseModel):
    kind: Literal["add_sets"]
    entry_ref: str
    sets: list[SetGroupInput] | None = Field(description="Null adds one copy of the last set")
    position: int | None = Field(ge=1, description="Set number the first new set gets; null means at the end")


class RemoveSets(BaseModel):
    kind: Literal["remove_sets"]
    set_refs: list[str]


class AddExercise(BaseModel):
    kind: Literal["add_exercise"]
    exercise: ExerciseInput
    sets: list[SetGroupInput] | None = Field(description="Null copies the last session")
    position: int | None = Field(ge=1, description="Place in the workout; null means at the end")


class RemoveExercise(BaseModel):
    kind: Literal["remove_exercise"]
    entry_ref: str


class SwapExercise(BaseModel):
    """Replace an exercise and all of its sets with another one, in the same place."""

    kind: Literal["swap_exercise"]
    entry_ref: str
    exercise: ExerciseInput
    sets: list[SetGroupInput] | None = Field(description="Null copies the new exercise's last session")


class MoveExercise(BaseModel):
    kind: Literal["move_exercise"]
    entry_ref: str
    position: int = Field(ge=1)


class SetDetails(BaseModel):
    """Null means leave as it is."""

    kind: Literal["set_details"]
    name: str | None
    notes: str | None = Field(description="The full new note; empty string clears it")
    performed_at: str | None = Field(description="Finished workouts only: local start, YYYY-MM-DDTHH:MM")
    duration_minutes: int | None = Field(ge=1, le=1440, description="Finished workouts only")


Edit = Annotated[
    UpdateSets | AddSets | RemoveSets | AddExercise | RemoveExercise | SwapExercise | MoveExercise | SetDetails,
    Field(discriminator="kind"),
]


class TemplateItemInput(BaseModel):
    exercise: ExerciseInput
    set_count: int = Field(ge=1, le=30)
    targets: list[SetGroupInput] | None = Field(
        description="Target values if the user gave them, adding up to set_count. Null keeps what's there."
    )


# --- Building drafts and changes ---

@dataclass
class ChatContext:
    request: ChatRequest
    draft: WorkoutDraft | None = None
    changes: list[Change] = field(default_factory=list)
    dropped_changes: bool = False
    state: AppState = None

    def __post_init__(self):
        self.draft = self.request.draft
        self._reset_state()
        try:
            for change in self.request.changes:
                self.state.apply(change)
                self.changes.append(change)
        except (StateError, AttributeError, TypeError):
            # The app moved on since these were proposed; they no longer fit.
            self.clear_changes()
            self.dropped_changes = True

    def _reset_state(self):
        reserved = json.dumps([c.model_dump() for c in self.request.changes])
        if self.request.draft:
            reserved += self.request.draft.model_dump_json()
        self.state = AppState(self.request.snapshot, self.request.local_time, reserved)

    def clear_changes(self):
        self.changes = []
        self._reset_state()

    def commit(self, build) -> list[Change]:
        """Run `build(state, record)` on a copy; keep it only if everything succeeds."""
        state, made = self.state.copy(), []

        def record(change: Change) -> Change:
            state.apply(change)
            made.append(change)
            return change

        build(state, record)
        self.state = state
        self.changes += made
        return made


def expand(groups: list[SetGroupInput]) -> list[SetValues]:
    sets = [SetValues(**g.model_dump(exclude={"count"})) for g in groups for _ in range(g.count)]
    if len(sets) > MAX_TOTAL_SETS:
        raise StateError(f"That is more than {MAX_TOTAL_SETS} sets.")
    return sets


def resolve_exercise(data: ExerciseInput, state: AppState, record) -> str:
    """Ref of an existing exercise, creating it first when it's new."""
    if (data.exercise_ref is None) == (data.new_exercise is None):
        raise StateError("Give exactly one of exercise_ref and new_exercise.")
    if data.exercise_ref is not None:
        return state.exercise(data.exercise_ref).id
    new = data.new_exercise
    existing = state.find_identity(new.name, new.equipment_type)
    if existing:
        return existing.id
    return record(Change(op="create_exercise", exercise_id=state.new_ref(), **new.model_dump())).exercise_id


def make_change(workout_ref: str, edit, state: AppState, record) -> None:
    workout = state.workout(workout_ref)
    # Sets added to a finished workout were done; in a live one they're still to do.
    done = workout is not state.data.active

    def new_sets(values: list[SetValues]) -> list[SetState]:
        if not values:
            raise StateError("At least one set is needed.")
        return [SetState(id=state.new_ref(), done=done, **v.model_dump()) for v in values]

    base = {"op": edit.kind, "workout_id": workout_ref}
    match edit:
        case UpdateSets():
            fields = [f for f in SET_FIELDS if getattr(edit, f) is not None or f in edit.clear]
            values = SetValues(**{f: None if f in edit.clear else getattr(edit, f) for f in fields})
            record(Change(**base, set_ids=edit.set_refs, fields=fields, values=values, done=edit.done))
        case RemoveSets():
            record(Change(**base, set_ids=edit.set_refs))
        case AddSets():
            entry = state._entry(workout, edit.entry_ref)
            values = expand(edit.sets) if edit.sets else [entry.sets[-1].values() if entry.sets else SetValues()]
            record(Change(**base, entry_id=entry.id, sets=new_sets(values), position=edit.position))
        case AddExercise() | SwapExercise():
            exercise = resolve_exercise(edit.exercise, state, record)
            values = expand(edit.sets) if edit.sets else state.prefill(exercise)
            entry_id = edit.entry_ref if edit.kind == "swap_exercise" else state.new_ref()
            position = edit.position if edit.kind == "add_exercise" else None
            record(Change(**base, entry_id=entry_id, exercise_id=exercise, sets=new_sets(values), position=position))
        case RemoveExercise():
            record(Change(**base, entry_id=edit.entry_ref))
        case MoveExercise():
            record(Change(**base, entry_id=edit.entry_ref, position=edit.position))
        case SetDetails():
            record(Change(op="update_workout", workout_id=workout_ref, name=edit.name, notes=edit.notes,
                          started_at=edit.performed_at, duration_minutes=edit.duration_minutes))


def build_draft(data: DraftInput, state: AppState) -> WorkoutDraft:
    name = state.clean_name(data.name)
    if not data.exercises:
        raise StateError("The draft needs at least one exercise.")
    if data.action == "start" and state.data.active:
        raise StateError(
            "A workout is already in progress. Use edit_workout to add to it, or finish or discard it "
            "with control_session first if the user wants a separate workout.")
    performed_at = None
    if data.action == "log":
        if data.performed_at is None:
            raise StateError("Action 'log' needs performed_at.")
        performed_at = state.check_past(data.performed_at, data.duration_minutes)

    # A scratch copy: exercises created for the draft aren't changes, they travel in it.
    scratch, exercises = state.copy(), []
    for item in data.exercises:
        created: list[Change] = []

        def record(change):
            scratch.apply(change)
            created.append(change)
            return change

        exercise = scratch.exercise(resolve_exercise(item, scratch, record))
        sets = expand(item.sets)
        if not sets:
            raise StateError(f"{exercise.name} has no sets.")
        scratch.check_values(exercise.id, [f for s in sets for f in SET_FIELDS if getattr(s, f) is not None])
        in_library = any(e.id == exercise.id for e in state.data.exercises)
        exercises.append(DraftExercise(
            exercise_id=exercise.id if in_library else None, name=exercise.name,
            equipment_type=exercise.equipment_type, body_part=exercise.body_part,
            rest_seconds=None if in_library else exercise.rest_seconds,
            notes=None if in_library else exercise.notes, sets=sets))
    if sum(len(e.sets) for e in exercises) > MAX_TOTAL_SETS:
        raise StateError(f"That is more than {MAX_TOTAL_SETS} sets.")
    return WorkoutDraft(
        action=data.action, name=name, notes=data.notes, performed_at=performed_at,
        duration_minutes=data.duration_minutes if data.action == "log" else None, exercises=exercises)


# --- Prompt ---

INSTRUCTIONS = """\
You are the assistant inside Kiln, a strength training app. You can do everything the user \
can do in the app. They're often mid-workout, dictating, in gym shorthand.

How it works
- Your tools prepare changes. The app lists them on a card and nothing happens until the \
user taps to apply them. So never say something has been done, saved, started or deleted; \
say it's ready.
- Changes add up until they're applied. "Pending" below shows what's already waiting, and \
the state below already includes it. Don't repeat pending changes. If the user takes \
something back or wants a different version, call clear_pending and then redo what they \
still want.
- "[App]" messages report what happened in the app, for example that changes were applied.
- Act on the first message when you reasonably can. Ask only when you can't tell what they \
mean and a wrong guess would lose data.
- Do exactly what was asked and nothing extra. If something doesn't exist, say so and don't \
guess at a substitute.
- You can also just answer questions about their training, using get_workouts. Don't change \
anything then.

Which tool
- save_draft: a whole new workout to start now (start), one that already happened (log), or \
a new template (template). For a change to a draft, send the full updated draft.
- edit_workout: anything inside the workout in progress, or inside a finished one.
- control_session: start an existing template, finish, discard, or skip the rest timer.
- edit_template, create_exercise, update_exercise, merge_exercises, save_chart, \
app_settings, delete_item: the rest of the app.
- Work out several requests in one message with several calls, in the order they should happen.

The workout in progress
- When one is in progress, assume messages are about it. The set marked NEXT is the one \
they're on. "Done", "got it" or "8 reps" mean: tick off NEXT, with those values if given.
- "The rest" or "remaining" means sets not done yet. Leave completed sets alone unless the \
user says they're wrong.
- swap_exercise throws away that exercise's sets. If some are already done, keep them: \
remove only the sets not done and add the new exercise right after.
- If they want to finish with no sets done, prepare it but mention discarding.
- "Finish" is just finish. Update the template only if they ask to.

Exercises
- Prefer the library. Match loosely on wording, abbreviations and typos (RDL, OHP, bench), \
but respect equipment: Chest Press on dumbbells and on a machine are different exercises. If \
several match and the user didn't say which, use the one in the workout being discussed, \
otherwise the one done most recently.
- If the library has no match, use new_exercise. Don't ask permission, but say which are new.
- What each type records: barbell, dumbbell, kettlebell and machineOther (also cables, bands \
and smith) take weight and reps; weightedBodyweight takes added weight and reps, negative \
for assistance; repsOnly takes reps; duration takes seconds; distance takes miles; \
weightedDistance takes weight and miles. An exercise's type can't be changed; create the \
right variant instead.
- Rest time and notes belong to the exercise and apply everywhere it's used. A note about \
today belongs on the workout. When adding to an existing note, send the old text plus the new.

Sets
- Weights are in pounds, distances in miles. Convert other units. Dumbbell and kettlebell \
weights are per hand.
- "3x10 at 135" means 3 sets of 10 at 135 lb. "135 for 10, 8, 6" means three sets.
- If they leave out weight, reps or set count, use the last session. If there's none, leave \
weight null instead of guessing, and use 3 sets of a sensible rep count.

Past workouts
- To edit one, find its set refs with get_workouts first. "Sunday" means the most recent \
Sunday. If two workouts fit, ask which.
- For log, work out performed_at from the current time. If no duration was given, leave it \
null and mention they can add it.

Permanent things: deleting, merging, discarding and logging out can't be undone. Prepare \
them only when clearly asked, and say in a few words what will be lost. Deleting an \
exercise also deletes its sets from every past workout; if they only want it out of one \
workout, use edit_workout. If they're deleting a duplicate, suggest merging.

Replies: one to three short plain sentences. No markdown, no refs like e12, and don't list \
what the card already shows. You can't play sounds, see video or change past app versions.
"""


def _workout_lines(workout: Workout, state: AppState, live: bool) -> list[str]:
    lines = [f"{workout.id} {workout.name} | started {workout.started_at}"
             + ("" if live or workout.duration_minutes is None else f" | {workout.duration_minutes} min")]
    if workout.notes:
        lines.append(f"  note: {workout.notes}")
    next_shown = not live
    for number, entry in enumerate(workout.exercises, 1):
        exercise = state.exercise(entry.exercise_id)
        lines.append(f"  {number}. [{entry.id}] {exercise.name} ({exercise.equipment_type}, {exercise.id})")
        for i, s in enumerate(entry.sets, 1):
            status = "done" if s.done else "not done"
            if not s.done and not next_shown:
                status, next_shown = "NEXT", True
            lines.append(f"     set {i} [{s.id}] {describe_values(s)} - {status}")
    return lines


def build_instructions(ctx: ChatContext) -> str:
    state, data = ctx.state, ctx.state.data
    lines = [INSTRUCTIONS, "Exercise library (ref | name | type | body part | rest | last session | note)"]
    for e in data.exercises:
        last = state.last_sets(e.id)
        last_text = f"{last[0]}: {describe_sets(last[1])}" if last else "never"
        note = f" | note: {e.notes}" if e.notes else ""
        lines.append(f"{e.id} | {e.name} | {e.equipment_type} | {e.body_part} | {e.rest_seconds} s | {last_text}{note}")

    lines.append("\nTemplates")
    for t in data.templates:
        items = "; ".join(
            f"{i.sets} x {state.label(i.exercise_id)} [{i.exercise_id}]"
            + (f" (targets {describe_sets(i.planned)})" if i.planned else "")
            for i in t.exercises)
        lines.append(f"{t.id} | {t.name} | {items}")

    lines.append("\nGraphs on the profile")
    for x in data.charts:
        span = f"{x.start_date} to {x.end_date}" if x.range == "custom" else x.range
        lines.append(f"{x.id} | {state.label(x.exercise_id)} [{x.exercise_id}] | {x.metric} | {span}")

    lines.append(f"\nRest timer sound: {data.alert_sound}")
    lines.append(f"\nMost recent of {len(data.workouts)} finished workouts (details: get_workouts)")
    lines += [f"{w.id} | {w.started_at} {datetime.fromisoformat(w.started_at):%a} | {w.name}" for w in data.workouts[:12]]

    now = ctx.request.local_time
    lines.append(f"\nCurrent local time: {now:%A %Y-%m-%dT%H:%M}")
    if data.active:
        lines.append("\nWorkout in progress" + (", rest timer running" if data.rest_timer_running else ""))
        lines += _workout_lines(data.active, state, live=True)
    else:
        lines.append("\nNo workout in progress")

    lines.append("\nPending changes" if ctx.changes else "\nPending changes: none")
    lines += [f"- {c.summary}" for c in ctx.changes]
    if ctx.dropped_changes:
        lines.append("Earlier pending changes were dropped because the app's data has changed since.")
    if ctx.draft:
        d = ctx.draft
        when = f", performed at {d.performed_at}, {d.duration_minutes} min" if d.performed_at else ""
        lines.append(f"\nPending draft: {d.name} (action {d.action}{when})" + (f", note: {d.notes}" if d.notes else ""))
        for e in d.exercises:
            origin = e.exercise_id or f"new, {e.body_part}, rest {e.rest_seconds} s"
            lines.append(f"- {e.name} [{origin}] ({e.equipment_type}): {describe_sets(e.sets)}")
    return "\n".join(lines)


# --- Tools ---

Context = RunContextWrapper[ChatContext]


def _commit(ctx: Context, build) -> str:
    try:
        made = ctx.context.commit(build)
    except StateError as e:
        return f"Nothing changed: {e} Fix this and try again, or tell the user if it can't be done."
    lines = ["Ready for the user to apply:", *(f"- {c.summary}" for c in made)]
    active = ctx.context.state.data.active
    if active and any(c.workout_id == active.id and c.op != "start_template" for c in made):
        lines += ["The workout is now:", *_workout_lines(active, ctx.context.state, live=True)]
    return "\n".join(lines)


@function_tool
def save_draft(ctx: Context, draft: DraftInput) -> str:
    """Prepare a whole new workout or template, replacing any pending draft."""
    try:
        ctx.context.draft = build_draft(draft, ctx.context.state)
    except StateError as e:
        return f"Not saved: {e} Fix this and call save_draft again."
    return "The draft is on the user's screen."


@function_tool
def edit_workout(ctx: Context, workout_ref: str, edits: list[Edit]) -> str:
    """Edit the workout in progress or a finished one. Edits run in order, all or nothing.

    Args:
        workout_ref: Workout ref such as w1.
        edits: What to change.
    """
    def build(state, record):
        if not edits:
            raise StateError("No edits were given.")
        for edit in edits:
            make_change(workout_ref, edit, state, record)
    return _commit(ctx, build)


@function_tool
def control_session(
    ctx: Context,
    action: Literal["start_template", "finish", "finish_and_update_template", "discard", "skip_rest"],
    template_ref: str | None,
) -> str:
    """Start an existing template, or end or continue the workout in progress.

    Args:
        action: discard throws the workout away. finish_and_update_template also makes the
            template it was started from match the workout's exercises and set counts.
        template_ref: Only for start_template.
    """
    op = {"finish": "finish_workout", "discard": "discard_workout"}.get(action, action)

    def build(state, record):
        starting = op == "start_template"
        record(Change(op=op, template_id=template_ref if starting else None,
                      workout_id=state.new_ref() if starting else None))
    return _commit(ctx, build)


@function_tool
def edit_template(
    ctx: Context, template_ref: str, name: str | None, exercises: list[TemplateItemInput] | None
) -> str:
    """Rename an existing template or change its exercises.

    Args:
        template_ref: Template ref such as t2.
        name: New name, or null to keep it.
        exercises: The full new list in order, including the ones that stay. Null keeps the list.
    """
    def build(state, record):
        items = None
        if exercises is not None:
            items = []
            for item in exercises:
                planned = expand(item.targets) if item.targets else None
                if planned and len(planned) != item.set_count:
                    raise StateError(f"targets has {len(planned)} sets but set_count is {item.set_count}.")
                items.append(TemplateItem(exercise_id=resolve_exercise(item.exercise, state, record),
                                          sets=item.set_count, planned=planned))
        record(Change(op="update_template", template_id=template_ref, name=name, items=items))
    return _commit(ctx, build)


@function_tool
def create_exercise(ctx: Context, exercise: NewExerciseInput) -> str:
    """Add an exercise to the library without putting it in a workout."""
    return _commit(ctx, lambda state, record: record(
        Change(op="create_exercise", exercise_id=state.new_ref(), **exercise.model_dump())))


@function_tool
def update_exercise(
    ctx: Context, exercise_ref: str, name: str | None, notes: str | None,
    rest_seconds: Annotated[int | None, Field(ge=0, le=900)], body_part: Body | None,
) -> str:
    """Rename a library exercise or change its note, rest time or body part. Null keeps a value.

    Args:
        exercise_ref: Library ref such as e12.
        name: New name.
        notes: The full new note; empty string clears it.
        rest_seconds: Rest between sets.
        body_part: Body part.
    """
    return _commit(ctx, lambda state, record: record(Change(
        op="update_exercise", exercise_id=exercise_ref, name=name, notes=notes,
        rest_seconds=rest_seconds, body_part=body_part)))


@function_tool
def merge_exercises(ctx: Context, source_ref: str, into_ref: str) -> str:
    """Move all history, templates and graphs from one exercise to another, then delete the first.

    Args:
        source_ref: The exercise that disappears.
        into_ref: The exercise that stays.
    """
    return _commit(ctx, lambda state, record: record(
        Change(op="merge_exercise", exercise_id=source_ref, into_id=into_ref)))


@function_tool
def save_chart(
    ctx: Context, chart_ref: str | None, exercise_ref: str, metric: Metric, range: Range,
    start_date: str | None, end_date: str | None,
) -> str:
    """Add a graph to the profile, or change an existing one. Send every value, changed or not.

    Args:
        chart_ref: Graph ref such as c1, or null for a new graph.
        exercise_ref: Library ref such as e12.
        metric: What to plot.
        range: Time span.
        start_date: YYYY-MM-DD, only for a custom range.
        end_date: YYYY-MM-DD, only for a custom range.
    """
    def build(state, record):
        if chart_ref is not None:
            state.chart(chart_ref)
        record(Change(op="save_chart", chart_id=chart_ref or state.new_ref(), exercise_id=exercise_ref,
                      metric=metric, range=range, start_date=start_date, end_date=end_date))
    return _commit(ctx, build)


@function_tool
def delete_item(ctx: Context, ref: str) -> str:
    """Permanently delete a finished workout (w), template (t), library exercise (e) or graph (c).

    Args:
        ref: Ref of the item. Not for sets or exercises inside a workout; use edit_workout there.
    """
    def build(state, record):
        data = state.data
        for items, op, key in (
            (data.workouts, "delete_workout", "workout_id"),
            (data.templates, "delete_template", "template_id"),
            (data.exercises, "delete_exercise", "exercise_id"),
            (data.charts, "delete_chart", "chart_id"),
        ):
            if any(item.id == ref for item in items):
                record(Change(op=op, **{key: ref}))
                return
        raise StateError(f"{ref} isn't a finished workout, template, exercise or graph.")
    return _commit(ctx, build)


@function_tool
def app_settings(ctx: Context, alert_sound: Sound | None, log_out: bool) -> str:
    """Change the rest timer sound, or log out.

    Args:
        alert_sound: New sound, or null to keep it.
        log_out: Only when the user explicitly asks to log out.
    """
    def build(state, record):
        if alert_sound is None and not log_out:
            raise StateError("Nothing to change was given.")
        if alert_sound is not None:
            record(Change(op="set_alert_sound", sound=alert_sound))
        if log_out:
            record(Change(op="log_out"))
    return _commit(ctx, build)


@function_tool
def clear_pending(ctx: Context) -> str:
    """Drop the pending draft and all pending changes that haven't been applied."""
    ctx.context.draft = None
    ctx.context.clear_changes()
    active = ctx.context.state.data.active
    lines = ["Cleared."]
    if active:
        lines += ["The workout is:", *_workout_lines(active, ctx.context.state, live=True)]
    return "\n".join(lines)


@function_tool
def get_workouts(
    ctx: Context, limit: Annotated[int, Field(ge=1, le=20)], name_contains: str | None,
    exercise_ref: str | None, date_from: str | None, date_to: str | None,
) -> str:
    """Read finished workouts with all their sets and refs, newest first. Filters combine.

    Args:
        limit: How many to return.
        name_contains: Only workouts whose name contains this.
        exercise_ref: Only workouts with this exercise.
        date_from: YYYY-MM-DD, inclusive.
        date_to: YYYY-MM-DD, inclusive.
    """
    state = ctx.context.state
    found = [
        w for w in state.data.workouts
        if (not name_contains or name_contains.casefold() in w.name.casefold())
        and (not exercise_ref or any(e.exercise_id == exercise_ref for e in w.exercises))
        and (not date_from or w.started_at[:10] >= date_from)
        and (not date_to or w.started_at[:10] <= date_to)
    ]
    if not found:
        return "No matching workouts."
    lines = [f"Showing {min(limit, len(found))} of {len(found)} matching workouts."]
    for w in found[:limit]:
        lines += _workout_lines(w, state, live=False)
    return "\n".join(lines)


TOOLS = [
    save_draft, edit_workout, control_session, edit_template, create_exercise, update_exercise,
    merge_exercises, save_chart, delete_item, app_settings, clear_pending, get_workouts,
]


# --- Entry point ---

def is_configured() -> bool:
    return bool(os.environ.get("OPENAI_API_KEY"))


async def run_chat(request: ChatRequest, model=None) -> ChatResponse:
    """Run one chat turn. `model` lets tests pass a scripted model."""
    context = ChatContext(request=request)
    agent = Agent[ChatContext](
        name="Kiln assistant",
        instructions=build_instructions(context),
        tools=TOOLS,
        model=model or os.environ.get("KILN_AGENT_MODEL") or DEFAULT_MODEL,
        # Edits depend on each other's results, so tools run one at a time.
        model_settings=ModelSettings(
            reasoning=Reasoning(effort="low"), verbosity="low", store=False, parallel_tool_calls=False),
    )
    messages = [
        {"role": "user", "content": f"[App] {m.content}"} if m.role == "event"
        else {"role": m.role, "content": m.content}
        for m in request.messages
    ]
    result = await Runner.run(
        agent, messages, context=context, max_turns=MAX_TURNS,
        # Traces would upload the user's workout history to the OpenAI dashboard.
        run_config=RunConfig(tracing_disabled=True),
    )
    reply = str(result.final_output or "").strip() or "Ready for you to check."
    return ChatResponse(reply=reply, draft=context.draft, changes=context.changes)
