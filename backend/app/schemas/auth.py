from pydantic import BaseModel, Field
from app.models.platform import UserRole


class FirebaseProfileSyncIn(BaseModel):
    display_name: str | None = Field(default=None, max_length=200)
    role: UserRole | None = None
