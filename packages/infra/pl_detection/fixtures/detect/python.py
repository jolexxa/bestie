import asyncio
from dataclasses import dataclass

@dataclass
class Job:
    name: str
    retries: int = 3

    async def run(self) -> None:
        for attempt in range(self.retries):
            await asyncio.sleep(0.1)
            print(f"{self.name} attempt {attempt}")
