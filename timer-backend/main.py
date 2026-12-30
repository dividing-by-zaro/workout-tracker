import asyncio
import os
from contextlib import asynccontextmanager

from dotenv import load_dotenv
load_dotenv()
from datetime import datetime, timezone, timedelta

from agents.exceptions import AgentsException
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from openai import AuthenticationError, OpenAIError, RateLimitError
from pydantic import BaseModel

import workout_agent
from apns import APNSClient
from backup import run_backup
from db import get_db, seed_users, close_client
from glade_sync import (
    backfill_to_glade,
    delete_workout_from_glade,
    is_sync_user,
    sync_workout_to_glade,
    update_workout_in_glade,
)
from models import WorkoutPayload


# --- Models ---

class ScheduleRequest(BaseModel):
    push_token: str
    duration_seconds: int
    content_state: dict
    device_id: str


class CancelRequest(BaseModel):
    device_id: str


class PendingTimer:
    def __init__(self, task: asyncio.Task):
        self.task = task


# Below the app's own 100 s request timeout, so it gets a real error message.
CHAT_TIMEOUT_SECONDS = 85


# --- App ---

pending_timers: dict[str, PendingTimer] = {}
apns_client: APNSClient | None = None


async def _backup_scheduler():
    """Run run_backup() every day at 00:00 UTC."""
    while True:
        now = datetime.now(timezone.utc)
        next_run = (now + timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
        await asyncio.sleep((next_run - now).total_seconds())
        try:
            result = await run_backup()
            print(f"Daily backup: {result}")
        except Exception as e:
            print(f"Daily backup failed: {e}")


@asynccontextmanager
async def lifespan(app: FastAPI):
    global apns_client
    apns_client = APNSClient(
        key_id=os.environ["APNS_KEY_ID"],
        team_id=os.environ["APNS_TEAM_ID"],
        environment=os.environ.get("APNS_ENVIRONMENT", "development"),
        key_path=os.environ.get("APNS_KEY_PATH"),
        key_base64=os.environ.get("APNS_KEY_BASE64"),
    )
    await seed_users()
    asyncio.create_task(backfill_to_glade())
    asyncio.create_task(_backup_scheduler())
    yield
    await apns_client.close()
    close_client()


app = FastAPI(lifespan=lifespan)


# --- Middleware ---

@app.middleware("http")
async def verify_api_key(request: Request, call_next):
    if request.url.path == "/health":
        return await call_next(request)

    auth_header = request.headers.get("authorization", "")
    if not auth_header.startswith("Bearer "):
        return JSONResponse(status_code=401, content={"error": "Invalid API key"})

    key = auth_header[7:]
    db = get_db()
    user = await db["users"].find_one({"api_key": key})
    if user is None:
        return JSONResponse(status_code=401, content={"error": "Invalid API key"})

    request.state.user = user
    return await call_next(request)


# --- Endpoints ---

@app.get("/health")
async def health():
    return {"status": "ok"}


@app.get("/api/me")
async def get_me(request: Request):
    user = request.state.user
    return {
        "name": user["name"],
        "created_at": user["created_at"].isoformat() if hasattr(user["created_at"], "isoformat") else str(user["created_at"]),
    }


async def _upsert_exercises(db, user_id, exercises, now):
    for ex in exercises:
        set_doc = {
            "exercise_type": ex.exercise_type,
            "body_part": ex.body_part,
            "equipment_type": ex.equipment_type,
            "updated_at": now,
        }
        # Only overwrite notes when the client has something to say; a None
        # payload shouldn't clobber notes set from a different device.
        if ex.exercise_notes is not None:
            set_doc["notes"] = ex.exercise_notes
        await db["exercises"].update_one(
            {
                "user_id": user_id,
                "name": ex.exercise_name,
                "equipment_type": ex.equipment_type,
            },
            {
                "$set": set_doc,
                "$setOnInsert": {
                    "user_id": user_id,
                    "name": ex.exercise_name,
                    "created_at": now,
                },
            },
            upsert=True,
        )


def _build_exercises_doc(exercises):
    return [
        {
            "order": ex.order,
            "exercise_name": ex.exercise_name,
            "exercise_type": ex.exercise_type,
            "body_part": ex.body_part,
            "equipment_type": ex.equipment_type,
            "exercise_notes": ex.exercise_notes,
            "sets": [
                {
                    "order": s.order,
                    "weight": s.weight,
                    "reps": s.reps,
                    "distance": s.distance,
                    "seconds": s.seconds,
                    "rpe": s.rpe,
                    "completed_at": s.completed_at,
                }
                for s in ex.sets
            ],
        }
        for ex in exercises
    ]


@app.post("/api/workouts", status_code=201)
async def create_workout(req: WorkoutPayload, request: Request):
    user = request.state.user
    user_id = user["_id"]
    db = get_db()
    now = datetime.now(timezone.utc)

    await _upsert_exercises(db, user_id, req.exercises, now)

    workout_doc = {
        "user_id": user_id,
        "local_id": req.local_id,
        "name": req.name,
        "started_at": req.started_at,
        "completed_at": req.completed_at,
        "duration_seconds": req.duration_seconds,
        "notes": req.notes,
        "exercises": _build_exercises_doc(req.exercises),
        "synced_at": now,
    }

    # Try insert; if duplicate (user_id + local_id), return 200 exists
    try:
        await db["workouts"].insert_one(workout_doc)
        if await is_sync_user(user_id):
            asyncio.create_task(sync_workout_to_glade(workout_doc))
        return JSONResponse(
            status_code=201,
            content={"status": "created", "local_id": req.local_id},
        )
    except Exception as e:
        if "duplicate key" in str(e).lower() or "E11000" in str(e):
            return JSONResponse(
                status_code=200,
                content={"status": "exists", "local_id": req.local_id},
            )
        raise


@app.put("/api/workouts/{local_id}")
async def update_workout(local_id: str, req: WorkoutPayload, request: Request):
    user = request.state.user
    user_id = user["_id"]
    db = get_db()
    now = datetime.now(timezone.utc)

    await _upsert_exercises(db, user_id, req.exercises, now)

    result = await db["workouts"].update_one(
        {"user_id": user_id, "local_id": local_id},
        {
            "$set": {
                "name": req.name,
                "started_at": req.started_at,
                "completed_at": req.completed_at,
                "duration_seconds": req.duration_seconds,
                "notes": req.notes,
                "exercises": _build_exercises_doc(req.exercises),
                "synced_at": now,
            }
        },
    )

    if result.matched_count == 0:
        return JSONResponse(
            status_code=404,
            content={"error": "Workout not found"},
        )

    if await is_sync_user(user_id):
        updated_doc = await db["workouts"].find_one(
            {"user_id": user_id, "local_id": local_id}
        )
        if updated_doc:
            asyncio.create_task(update_workout_in_glade(updated_doc))

    return {"status": "updated", "local_id": local_id}


@app.delete("/api/workouts/{local_id}")
async def delete_workout(local_id: str, request: Request):
    user = request.state.user
    db = get_db()

    result = await db["workouts"].delete_one(
        {"user_id": user["_id"], "local_id": local_id}
    )

    if result.deleted_count == 0:
        return JSONResponse(
            status_code=404,
            content={"error": "Workout not found"},
        )

    if await is_sync_user(user["_id"]):
        asyncio.create_task(delete_workout_from_glade(local_id))

    return {"status": "deleted", "local_id": local_id}


@app.delete("/api/exercises")
async def delete_exercise_metadata(
    name: str,
    request: Request,
    equipment_type: str | None = None,
):
    """Remove obsolete exercise metadata after a client rename, merge, or delete.

    Workout documents are updated separately and remain the source of truth for
    historical exercise data.
    """
    user = request.state.user
    db = get_db()
    result = await db["exercises"].delete_one({
        "user_id": user["_id"],
        "name": name,
        "equipment_type": equipment_type,
    })

    if result.deleted_count == 0:
        return JSONResponse(
            status_code=404,
            content={"error": "Exercise not found"},
        )

    return {
        "status": "deleted",
        "name": name,
        "equipment_type": equipment_type,
    }


@app.get("/api/workouts/status")
async def get_sync_status(request: Request):
    user = request.state.user
    db = get_db()
    count = await db["workouts"].count_documents({"user_id": user["_id"]})
    return {"synced_count": count}


@app.get("/api/workouts/ids")
async def get_workout_ids(request: Request):
    user = request.state.user
    db = get_db()
    cursor = db["workouts"].find(
        {"user_id": user["_id"]},
        {"local_id": 1, "_id": 0},
    )
    ids = [doc["local_id"] async for doc in cursor]
    return {"local_ids": ids}


@app.post("/api/chat/workout", response_model_exclude_none=True)
async def chat_workout(req: workout_agent.ChatRequest) -> workout_agent.ChatResponse:
    """One turn of the workout chat. Returns proposed changes; saves nothing."""
    if not workout_agent.is_configured():
        return JSONResponse(
            status_code=503,
            content={"error": "Workout chat isn't set up. Add OPENAI_API_KEY to the backend."},
        )
    # Failures use 500/503, not 502/504: Cloudflare replaces the body of those with
    # its own error page, so the app would never see the message.
    try:
        async with asyncio.timeout(CHAT_TIMEOUT_SECONDS):
            return await workout_agent.run_chat(req)
    except TimeoutError:
        print("Workout chat timed out")
        return JSONResponse(
            status_code=503, content={"error": "That took too long. Please try again."}
        )
    except (AgentsException, OpenAIError) as e:
        print(f"Workout chat failed: {type(e).__name__}: {e}")
        if isinstance(e, AuthenticationError):
            message = "OpenAI rejected the server's API key. It may be wrong or expired."
        elif isinstance(e, RateLimitError):
            message = "OpenAI's usage limit was reached. Check your billing, or try again soon."
        else:
            message = "The workout builder had a problem. Please try again."
        return JSONResponse(status_code=500, content={"error": message})


@app.post("/api/sync-glade")
async def trigger_glade_sync():
    asyncio.create_task(backfill_to_glade())
    return {"status": "sync_started"}


@app.post("/api/timer/schedule")
async def schedule_timer(req: ScheduleRequest):
    # Cancel existing timer for this device
    existing = pending_timers.pop(req.device_id, None)
    if existing and not existing.task.done():
        existing.task.cancel()

    fire_at = datetime.now(timezone.utc) + timedelta(seconds=req.duration_seconds)

    async def _fire():
        await asyncio.sleep(req.duration_seconds)
        try:
            response = await apns_client.send_live_activity_update(
                push_token=req.push_token,
                content_state=req.content_state,
            )
            if response.status_code != 200:
                print(f"APNS error {response.status_code}: {response.text}")
        except Exception as e:
            print(f"APNS send failed: {e}")
        finally:
            # Only drop our own entry — a newer timer for this device may have replaced it
            entry = pending_timers.get(req.device_id)
            if entry is not None and entry.task is asyncio.current_task():
                pending_timers.pop(req.device_id, None)

    task = asyncio.create_task(_fire())
    pending_timers[req.device_id] = PendingTimer(task=task)

    return {"status": "scheduled", "fire_at": fire_at.isoformat()}


@app.post("/api/backup")
async def trigger_backup():
    result = await run_backup()
    return {"result": result}


@app.post("/api/timer/cancel")
async def cancel_timer(req: CancelRequest):
    existing = pending_timers.pop(req.device_id, None)
    if existing and not existing.task.done():
        existing.task.cancel()
        return {"status": "cancelled"}
    return {"status": "no_pending_timer"}


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)
