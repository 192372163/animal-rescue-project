from typing import Literal

from pydantic import BaseModel, Field, model_validator

from app.models.platform import UserRole


class AdminUserUpdate(BaseModel):
    active: bool | None = None
    role: UserRole | None = None

    @model_validator(mode="after")
    def require_change_and_prohibit_admin_grants(self):
        if not self.model_fields_set.intersection({"active", "role"}):
            raise ValueError("Provide active and/or role.")
        if self.role == UserRole.ADMINISTRATOR:
            raise ValueError(
                "Administrator roles must be provisioned with the local command."
            )
        return self


class AdminVerificationUpdate(BaseModel):
    status: Literal["approved", "rejected"]
    reason: str | None = Field(default=None, max_length=1000)

    @model_validator(mode="after")
    def require_rejection_reason(self):
        if self.status == "rejected" and not (self.reason and self.reason.strip()):
            raise ValueError("A rejection reason is required.")
        return self


class AdminRescueAssignmentUpdate(BaseModel):
    organization_id: str = Field(min_length=1, max_length=36)
    volunteer_id: str = Field(min_length=1, max_length=36)
    reason: str | None = Field(default=None, max_length=1000)


class AdminRescueEscalation(BaseModel):
    reason: str = Field(min_length=1, max_length=1000)

    @model_validator(mode="after")
    def require_nonempty_reason(self):
        if not self.reason.strip():
            raise ValueError("An escalation reason is required.")
        return self
