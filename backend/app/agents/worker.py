"""Bounded PostgreSQL scheduler; maintenance cannot inspect private job context."""

from concurrent.futures import ThreadPoolExecutor
from threading import Event
from uuid import UUID

from app.agents.service import AIError

SYSTEM_ACTOR = UUID(int=0)  # No application role; only fixed maintenance functions are callable.


class Scheduler:
    def __init__(self, maintenance, service, *, batch_size=20, concurrency=2, poll_seconds=2.0):
        if type(batch_size) is not int or not 1 <= batch_size <= 100:
            raise ValueError("Invalid scheduler batch")
        if type(concurrency) is not int or not 1 <= concurrency <= 16:
            raise ValueError("Invalid scheduler concurrency")
        if not isinstance(poll_seconds, (float, int)) or not 0.5 <= poll_seconds <= 60:
            raise ValueError("Invalid scheduler poll interval")
        self.maintenance, self.service = maintenance, service
        self.batch_size, self.concurrency, self.poll_seconds = batch_size, concurrency, poll_seconds

    def owners(self):
        with self.maintenance.transaction(SYSTEM_ACTOR) as c:
            cleaned = c.execute(
                "select app_private.maintain_ai_jobs(%s) as count", (self.batch_size,)
            ).fetchone()["count"]
        with self.maintenance.transaction(SYSTEM_ACTOR) as c:
            c.execute("select app_private.maintain_ingestion(%s)", (self.batch_size,))
        with self.maintenance.transaction(SYSTEM_ACTOR) as c:
            rows = c.execute(
                "select * from app_private.ai_worker_owners(%s)", (self.batch_size,)
            ).fetchall()
        return cleaned, list(dict.fromkeys(row["owner_id"] for row in rows))

    def tick(self, stop=None):
        stop = stop if stop is not None else Event()
        cleaned, owners = self.owners()
        results = []

        def work(owner):
            if stop.is_set():
                return "STOPPED"
            try:
                value = self.service.work_once(owner)
                return "NO_JOB" if value is None else value.status
            except AIError as error:
                if error.code in ("forbidden", "stale_ai_lease"):
                    return error.code
                raise

        # No maintenance connection/lock is retained while workers call external providers.
        with ThreadPoolExecutor(max_workers=self.concurrency) as executor:
            for outcome in executor.map(work, owners):
                results.append(outcome)
        return {"cleaned": cleaned, "outcomes": results}

    def run(self, stop):
        while not stop.is_set():
            self.tick(stop)
            stop.wait(self.poll_seconds)  # Also wait after nonempty batches; never spin.
