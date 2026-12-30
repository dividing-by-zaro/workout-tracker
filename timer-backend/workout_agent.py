"""Chat-to-create workouts, built on the OpenAI Agents SDK.

The phone owns all workout data, so this module never writes any. The app sends
its exercise library, templates and the conversation; the agent builds a draft
through the `save_draft` tool; the app previews that draft and applies it only
when the user taps a button. Exercises that don't exist yet travel inside the
draft and are created on the device at that point.
"""

import os
import re
import unicodedata
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from typing import Any, Literal

from agents import Agent, ModelSettings, RunConfig, RunContextWrapper, Runner, function_tool
from openai.types.shared import Reasoning
from pydantic import BaseModel, Field

DEFAULT_MODEL = "gpt-6.2-sol"
MAX_TURNS = 10
MAX_TOTAL_SETS = 150

Equipment = Literal[
    "barbell", "dumbbell", "kettlebell", "machineOther", "weightedBodyweight",
    "repsOnly", "duration", "distance", "weightedDistance",
]
Body = Literal[
    "chest", "back", "shoulders", "arms", "legs", "core", "cardio", "fullBody", "other",
]
Action = Literal["start", "add_to_active", "log", "template", "exercises"]

# Mirrors EquipmentType.tracks* in the app: which set fields each type can show.
_WEIGHT_REPS = frozenset({"weight", "reps"})
TRACKED_FIELDS: dict[str, frozenset[str]] = {
    "barbell": _WEIGHT_REPS,
    "dumbbell": _WEIGHT_REPS,
    "kettlebell": _WEIGHT_REPS,
    "machineOther": _WEIGHT_REPS,
    "weightedBodyweight": _WEIGHT_REPS,
    "repsOnly": frozenset({"reps"}),
    "duration": frozenset({"seconds"}),
    "distance": frozenset({"distance"}),
    "weightedDistance": frozenset({"weight", "distance"}),
}


# --- Wire format shared with the app ---

class SetValues(BaseModel):
    weight: float | None = None
    reps: int | None = None
    distance: float | None = None
    seconds: float | None = None
    rpe: float | None = None


class ChatMessage(BaseModel):
    role: Literal["user", "assistant"]
    content: str = Field(min_length=1, max_length=8000)


class LibraryExercise(BaseModel):
    id: str
    name: str
    equipment_type: Equipment
    body_part: Body
    last_performed: str | None = None
    last_sets: list[SetValues] = []


class LibraryTemplateExercise(BaseModel):
    exercise_id: str
    sets: int


class LibraryTemplate(BaseModel):
    id: str
    name: str
    exercises: list[LibraryTemplateExercise] = []


class DraftExercise(BaseModel):
    exercise_id: str | None  # None means the app must create it
    name: str
    equipment_type: Equipment
    body_part: Body
    rest_seconds: int | None = None
    notes: str | None = None
    sets: list[SetValues]


class WorkoutDraft(BaseModel):
    action: Action
    name: str
    notes: str | None = None
    template_id: str | None = None
    performed_at: str | None = None
    duration_minutes: int | None = None
    exercises: list[DraftExercise]


class ActiveWorkout(BaseModel):
    name: str
    exercises: list[str] = []


class ChatRequest(BaseModel):
    messages: list[ChatMessage] = Field(min_length=1, max_length=60)
    exercises: list[LibraryExercise] = Field(default=[], max_length=2000)
    templates: list[LibraryTemplate] = Field(default=[], max_length=300)
    draft: WorkoutDraft | None = None
    active_workout: ActiveWorkout | None = None
    local_time: datetime


class ChatResponse(BaseModel):
    reply: str
    draft: WorkoutDraft | None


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


class DraftExerciseInput(BaseModel):
    """Set exactly one of exercise_ref and new_exercise."""

    exercise_ref: str | None = Field(description="Library ref such as e12")
    new_exercise: NewExerciseInput | None
    sets: list[SetGroupInput]


class DraftInput(BaseModel):
    action: Action
    name: str = Field(description="Short workout or template name")
    notes: str | None
    template_ref: str | None = Field(
        description="Only with action 'template', to replace an existing template, e.g. t2"
    )
    performed_at: str | None = Field(
        description="Only with action 'log': local start time as YYYY-MM-DDTHH:MM"
    )
    duration_minutes: int | None = Field(ge=1, le=1440, description="Only with action 'log'")
    exercises: list[DraftExerciseInput]


class DraftError(ValueError):
    """The draft can't be used as is. The message is written for the model."""


@dataclass
class ChatContext:
    request: ChatRequest
    db: Any
    user_id: Any
    draft: WorkoutDraft | None = None
    exercises_by_ref: dict[str, LibraryExercise] = field(default_factory=dict)
    templates_by_ref: dict[str, LibraryTemplate] = field(default_factory=dict)

    def __post_init__(self):
        self.draft = self.request.draft
        self.exercises_by_ref = {f"e{i}": e for i, e in enumerate(self.request.exercises, 1)}
        self.templates_by_ref = {f"t{i}": t for i, t in enumerate(self.request.templates, 1)}


# --- Draft validation ---

def identity_key(name: str, equipment_type: str) -> tuple[str, str]:
    """Same rule as Exercise.identityKey in the app: normalized name + equipment."""
    decomposed = unicodedata.normalize("NFKD", " ".join(name.split()))
    plain = "".join(c for c in decomposed if not unicodedata.combining(c))
    return plain.casefold(), equipment_type


def _expand_sets(label: str, equipment: str, groups: list[SetGroupInput]) -> list[SetValues]:
    tracked = TRACKED_FIELDS[equipment]
    sets: list[SetValues] = []
    for group in groups:
        values = group.model_dump(exclude={"count"})
        extra = [
            name for name in ("weight", "reps", "distance", "seconds")
            if values[name] is not None and name not in tracked
        ]
        if extra:
            raise DraftError(
                f"{label} is '{equipment}', which only records {', '.join(sorted(tracked))}, "
                f"but its sets have {', '.join(extra)}. Use a variant with a fitting "
                "equipment type (create one if needed), or drop those values."
            )
        sets.extend(SetValues(**values) for _ in range(group.count))
    return sets


def build_draft(data: DraftInput, ctx: ChatContext) -> WorkoutDraft:
    if not data.name.strip():
        raise DraftError("The draft needs a name.")
    if not data.exercises:
        raise DraftError("The draft needs at least one exercise.")

    active = ctx.request.active_workout
    if data.action == "start" and active:
        raise DraftError("A workout is already in progress. Use action 'add_to_active' instead.")
    if data.action == "add_to_active" and not active:
        raise DraftError("No workout is in progress. Use action 'start' instead.")

    template_id = None
    if data.template_ref is not None:
        if data.action != "template":
            raise DraftError("template_ref only goes with action 'template'.")
        template = ctx.templates_by_ref.get(data.template_ref)
        if template is None:
            raise DraftError(f"There is no template {data.template_ref}.")
        template_id = template.id

    performed_at = None
    if data.action == "log":
        if data.performed_at is None:
            raise DraftError("Action 'log' needs performed_at.")
        try:
            performed = datetime.fromisoformat(data.performed_at).replace(tzinfo=None)
        except ValueError:
            raise DraftError("performed_at must look like 2026-01-31T17:30.") from None
        end = performed + timedelta(minutes=data.duration_minutes or 0)
        if end > ctx.request.local_time.replace(tzinfo=None) + timedelta(minutes=1):
            raise DraftError("A logged workout can't end in the future. Check the time and duration.")
        performed_at = performed.strftime("%Y-%m-%dT%H:%M")

    by_identity = {identity_key(e.name, e.equipment_type): e for e in ctx.request.exercises}
    exercises: list[DraftExercise] = []
    for item in data.exercises:
        if (item.exercise_ref is None) == (item.new_exercise is None):
            raise DraftError("Each exercise needs exactly one of exercise_ref and new_exercise.")

        existing: LibraryExercise | None
        if item.exercise_ref is not None:
            existing = ctx.exercises_by_ref.get(item.exercise_ref)
            if existing is None:
                raise DraftError(f"There is no exercise {item.exercise_ref} in the library.")
        else:
            existing = by_identity.get(
                identity_key(item.new_exercise.name, item.new_exercise.equipment_type)
            )

        if existing is not None:
            exercise = DraftExercise(
                exercise_id=existing.id,
                name=existing.name,
                equipment_type=existing.equipment_type,
                body_part=existing.body_part,
                sets=_expand_sets(existing.name, existing.equipment_type, item.sets),
            )
        else:
            new = item.new_exercise
            name = " ".join(new.name.split())
            if not name:
                raise DraftError("A new exercise needs a name.")
            exercise = DraftExercise(
                exercise_id=None,
                name=name,
                equipment_type=new.equipment_type,
                body_part=new.body_part,
                rest_seconds=new.rest_seconds,
                notes=new.notes,
                sets=_expand_sets(name, new.equipment_type, item.sets),
            )

        if data.action != "exercises" and not exercise.sets:
            raise DraftError(f"{exercise.name} has no sets.")
        exercises.append(exercise)

    if data.action == "exercises" and all(e.exercise_id for e in exercises):
        raise DraftError("Those exercises are already in the library, so there is nothing to create.")
    if sum(len(e.sets) for e in exercises) > MAX_TOTAL_SETS:
        raise DraftError(f"That is more than {MAX_TOTAL_SETS} sets.")

    return WorkoutDraft(
        action=data.action,
        name=data.name.strip(),
        notes=data.notes,
        template_id=template_id,
        performed_at=performed_at,
        duration_minutes=data.duration_minutes if data.action == "log" else None,
        exercises=exercises,
    )


# --- Prompt ---

def _number(value: float) -> str:
    return f"{value:g}"


def describe_sets(sets: list[SetValues]) -> str:
    """Compact set list for the prompt: '3 sets of 135 lb x 10; 1 set of 145 lb x 8'."""
    groups: list[tuple[str, int]] = []
    for s in sets:
        parts = []
        if s.weight is not None:
            parts.append(f"{_number(s.weight)} lb")
        if s.reps is not None:
            parts.append(f"x {s.reps}")
        if s.distance is not None:
            parts.append(f"{_number(s.distance)} mi")
        if s.seconds is not None:
            parts.append(f"{_number(s.seconds)} s")
        if s.rpe is not None:
            parts.append(f"RPE {_number(s.rpe)}")
        text = " ".join(parts) or "blank"
        if groups and groups[-1][0] == text:
            groups[-1] = (text, groups[-1][1] + 1)
        else:
            groups.append((text, 1))
    return "; ".join(f"{n} set{'s' if n > 1 else ''} of {text}" for text, n in groups)


INSTRUCTIONS = """\
You are the workout builder inside Kiln, a strength training app. The user describes a \
workout, often dictated and in gym shorthand, and you turn it into a complete draft so \
they never have to type in sets themselves.

How it works
- Call save_draft with the whole draft. The app shows it as a card with a button that \
applies it. Nothing is saved until the user taps that button, so never say that something \
has been started, logged, saved or created. Say that it's ready.
- save_draft replaces the previous draft. For a change, send the full updated draft and \
keep everything the user didn't ask to change.
- Act on the first message whenever you reasonably can. Ask a question only if you can't \
make a sensible draft without the answer.

Choosing the action
- start: a workout to do now. This is the default when no workout is in progress.
- add_to_active: exercises to add to the workout in progress. This is the default when one is.
- log: a workout that already happened ("I did", "this morning"). Work out performed_at \
from the current local time. If they gave no duration, leave it null and mention that they \
can tell you how long it took.
- template: a reusable routine to save, or a change to an existing one (set template_ref).
- exercises: only add new exercises to the library, with no workout. Leave sets empty.

Exercises
- Prefer the library. Match loosely on wording, abbreviations and typos (RDL, OHP, bench), \
but respect equipment: Chest Press on dumbbells and on a machine are different exercises. If \
several match and the user didn't say which, pick the one performed most recently.
- If the library really has no match, use new_exercise. You can create any exercise; don't \
ask permission. Mention in your reply which ones are new.
- What each equipment type records: barbell, dumbbell, kettlebell and machineOther (also \
cables, bands and smith) take weight and reps; weightedBodyweight takes added weight and \
reps, with negative weight for assistance; repsOnly takes reps; duration takes seconds; \
distance takes miles; weightedDistance takes weight and miles.

Sets
- Weights are in pounds and distances in miles. Convert other units. Dumbbell and kettlebell \
weights are per hand.
- "3x10 at 135" means 3 sets of 10 reps at 135 lb. "135 for 10, 8, 6" means three sets.
- Include warm-up and drop sets as ordinary sets.
- If the user leaves out weight, reps or set count, use the last session shown in the \
library. If there's no history, leave the weight null instead of guessing, and use 3 sets \
of a sensible rep count.
- If the user asks you to design the workout, do it from their library and history.
- Use the history tools when the user refers to earlier sessions beyond the last one.

Replies: one to three short plain sentences, no markdown and no list of the sets, because \
the card already shows them. You can't edit or delete past workouts or rename, merge or \
delete exercises; the History and Exercises tabs do that.
"""


def build_instructions(ctx: ChatContext) -> str:
    req = ctx.request
    ref_by_id = {e.id: ref for ref, e in ctx.exercises_by_ref.items()}

    lines = [INSTRUCTIONS, "Exercise library (ref | name | equipment | body part | last session)"]
    for ref, e in ctx.exercises_by_ref.items():
        last = f"{e.last_performed}: {describe_sets(e.last_sets)}" if e.last_sets else "never"
        lines.append(f"{ref} | {e.name} | {e.equipment_type} | {e.body_part} | {last}")
    if not ctx.exercises_by_ref:
        lines.append("(empty)")

    lines.append("\nTemplates (ref | name | exercises)")
    for ref, t in ctx.templates_by_ref.items():
        items = ", ".join(f"{ref_by_id.get(x.exercise_id, '?')} x {x.sets} sets" for x in t.exercises)
        lines.append(f"{ref} | {t.name} | {items}")
    if not ctx.templates_by_ref:
        lines.append("(none)")

    lines.append(f"\nCurrent local time: {req.local_time.strftime('%A %Y-%m-%dT%H:%M')}")
    if req.active_workout:
        done = ", ".join(req.active_workout.exercises) or "no exercises yet"
        lines.append(f"Workout in progress: {req.active_workout.name} ({done})")
    else:
        lines.append("Workout in progress: none")

    if ctx.draft:
        lines.append(f"\nCurrent draft: {ctx.draft.name} (action {ctx.draft.action})")
        if ctx.draft.template_id:
            ref = next((r for r, t in ctx.templates_by_ref.items() if t.id == ctx.draft.template_id), None)
            lines.append(f"Replaces template: {ref}")
        if ctx.draft.performed_at:
            lines.append(f"Performed at {ctx.draft.performed_at}, minutes: {ctx.draft.duration_minutes}")
        if ctx.draft.notes:
            lines.append(f"Notes: {ctx.draft.notes}")
        for e in ctx.draft.exercises:
            ref = ref_by_id.get(e.exercise_id) if e.exercise_id else None
            origin = ref or f"new, {e.body_part}, rest {e.rest_seconds} s"
            lines.append(f"- {e.name} [{origin}] ({e.equipment_type}): {describe_sets(e.sets)}")
    return "\n".join(lines)


# --- Tools ---

@function_tool
async def save_draft(ctx: RunContextWrapper[ChatContext], draft: DraftInput) -> str:
    """Replace the draft shown to the user with this complete one."""
    try:
        ctx.context.draft = build_draft(draft, ctx.context)
    except DraftError as e:
        return f"Not saved: {e} Fix this and call save_draft again."
    return "Draft is on the user's screen."


def _describe_workout(doc: dict, only: tuple[str, str | None] | None = None) -> str:
    lines = [f"{doc['started_at']:%Y-%m-%d} (UTC) {doc['name']}"]
    for e in doc.get("exercises", []):
        if only and (e["exercise_name"], e.get("equipment_type")) != only:
            continue
        sets = [SetValues(**{k: s.get(k) for k in SetValues.model_fields}) for s in e["sets"]]
        lines.append(f"- {e['exercise_name']} ({e.get('equipment_type')}): {describe_sets(sets)}")
    return "\n".join(lines)


@function_tool
async def get_recent_workouts(
    ctx: RunContextWrapper[ChatContext], limit: int, name_contains: str | None
) -> str:
    """Read the user's completed workouts, newest first.

    Args:
        limit: How many to return, 1 to 15.
        name_contains: Only workouts whose name contains this text.
    """
    query: dict[str, Any] = {"user_id": ctx.context.user_id}
    if name_contains:
        query["name"] = {"$regex": re.escape(name_contains), "$options": "i"}
    cursor = ctx.context.db["workouts"].find(query).sort("started_at", -1).limit(max(1, min(limit, 15)))
    docs = [doc async for doc in cursor]
    return "\n\n".join(_describe_workout(d) for d in docs) or "No matching workouts."


@function_tool
async def get_exercise_history(
    ctx: RunContextWrapper[ChatContext], exercise_ref: str, limit: int
) -> str:
    """Read the sets from past sessions of one library exercise, newest first.

    Args:
        exercise_ref: Library ref such as e12.
        limit: How many sessions to return, 1 to 20.
    """
    exercise = ctx.context.exercises_by_ref.get(exercise_ref)
    if exercise is None:
        return f"There is no exercise {exercise_ref} in the library."
    match = {"exercise_name": exercise.name, "equipment_type": exercise.equipment_type}
    cursor = (
        ctx.context.db["workouts"]
        .find({"user_id": ctx.context.user_id, "exercises": {"$elemMatch": match}})
        .sort("started_at", -1)
        .limit(max(1, min(limit, 20)))
    )
    only = (exercise.name, exercise.equipment_type)
    docs = [doc async for doc in cursor]
    return "\n\n".join(_describe_workout(d, only) for d in docs) or "No past sessions."


# --- Entry point ---

def is_configured() -> bool:
    return bool(os.environ.get("OPENAI_API_KEY"))


async def run_chat(request: ChatRequest, db, user_id, model=None) -> ChatResponse:
    """Run one chat turn. `model` lets tests pass a scripted model."""
    context = ChatContext(request=request, db=db, user_id=user_id)
    agent = Agent[ChatContext](
        name="Kiln workout builder",
        instructions=build_instructions(context),
        tools=[save_draft, get_recent_workouts, get_exercise_history],
        model=model or os.environ.get("KILN_AGENT_MODEL") or DEFAULT_MODEL,
        model_settings=ModelSettings(reasoning=Reasoning(effort="low"), verbosity="low", store=False),
    )
    result = await Runner.run(
        agent,
        [{"role": m.role, "content": m.content} for m in request.messages],
        context=context,
        max_turns=MAX_TURNS,
        # Traces would upload the user's workout history to the OpenAI dashboard.
        run_config=RunConfig(tracing_disabled=True),
    )
    reply = str(result.final_output or "").strip() or "Your draft is ready."
    return ChatResponse(reply=reply, draft=context.draft)
