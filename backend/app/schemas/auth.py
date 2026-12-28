from pydantic import BaseModel, Field


class FirebaseProfileSyncIn(BaseModel):
    display_name: str | None = Field(default=None, max_length=200)
