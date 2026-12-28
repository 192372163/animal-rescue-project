from typing import Literal

from pydantic import BaseModel, Field


class PushDeviceTokenIn(BaseModel):
    token: str = Field(min_length=1, max_length=4096)
    platform: Literal["android", "web"]


class PushDeviceTokenDelete(BaseModel):
    token: str = Field(min_length=1, max_length=4096)
