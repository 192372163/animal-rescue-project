from datetime import datetime
from pydantic import BaseModel, Field


class RescueCreate(BaseModel):
    animal: str = Field(min_length=1, max_length=32)
    emergency: str = Field(min_length=1, max_length=100)
    location_text: str | None = Field(default=None, max_length=500)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    source: str = Field(default="mobile", max_length=20)


class RescueStatusUpdate(BaseModel):
    status: str
    note: str | None = Field(default=None, max_length=1000)


class RescueHistoryOut(BaseModel):
    status: str
    note: str | None
    changed_by: str | None
    created_at: datetime


class RescueOut(BaseModel):
    id: str
    public_id: str
    reporter_id: str | None = None
    animal: str
    emergency: str
    location_text: str | None
    latitude: float | None
    longitude: float | None
    status: str
    created_at: datetime
    updated_at: datetime

