"""Sends every capability's sentence to the real model and checks the end state.

    OPENAI_API_KEY=... uv run python evals/run.py [case-id ...]

Costs a little OpenAI credit. Uses only the made-up data in tests/capabilities.py.
"""

import asyncio
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "tests"))

from harness import apply_response, final_state, make_request, wa
from capabilities import CASES
from test_capabilities import passes


async def main() -> int:
    wanted = set(sys.argv[1:])
    if unknown := wanted - {c.id for c in CASES}:
        sys.exit(f"No such case: {', '.join(sorted(unknown))}")
    limit = asyncio.Semaphore(4)

    async def run(case) -> bool:
        async with limit:
            try:
                response = await asyncio.wait_for(wa.run_chat(make_request(case)), 90)
            except Exception as e:
                print(f"ERROR {case.id}: {type(e).__name__}")
                return False
        good = passes(case, final_state(apply_response(case, response), response))
        print(f"{'ok   ' if good else 'WRONG'} {case.id}")
        if not good:
            print(f"      said:  {case.say}\n      reply: {response.reply}")
            for line in [c.summary for c in response.changes] + ([f"draft: {response.draft}"] if response.draft else []):
                print(f"      - {line}")
        return good

    results = await asyncio.gather(*(run(c) for c in CASES if not wanted or c.id in wanted))
    print(f"{sum(results)} of {len(results)} right")
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
