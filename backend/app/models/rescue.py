import enum
import uuid
from datetime import datetime, timezone
from sqlalchemy import JSON, Enum, Float, ForeignKey, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


class RescueStatus(str, enum.Enum):
    SUBMITTED = "SUBMITTED"
    UNDER_REVIEW = "UNDER_REVIEW"
    NGO_NOTIFIED = "NGO_NOTIFIED"
    ACCEPTED = "ACCEPTED"
    VOLUNTEER_ASSIGNED = "VOLUNTEER_ASSIGNED"
    EN_ROUTE = "EN_ROUTE"
    ARRIVED = "ARRIVED"
    RESCUED = "RESCUED"
    HOSPITAL_ADMITTED = "HOSPITAL_ADMITTED"
    UNDER_TREATMENT = "UNDER_TREATMENT"
    RECOVERING = "RECOVERING"
    REHABILITATED = "REHABILITATED"
    COMPLETED = "COMPLETED"
    CANCELLED = "CANCELLED"
    REJECTED = "REJECTED"


class Rescue(Base):
    __tablename__ = "rescues"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    reporter_id: Mapped[str | None] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"), nullable=True, index=True
    )
    public_id: Mapped[str] = mapped_column(String(32), unique=True, index=True)
    animal: Mapped[str] = mapped_column(String(32))
    emergency: Mapped[str] = mapped_column(String(100))
    location_text: Mapped[str | None] = mapped_column(String(500), nullable=True)
    latitude: Mapped[float | None] = mapped_column(Float, nullable=True)
    longitude: Mapped[float | None] = mapped_column(Float, nullable=True)
    status: Mapped[RescueStatus] = mapped_column(
        Enum(RescueStatus), default=RescueStatus.SUBMITTED, index=True
    )
    idempotency_key: Mapped[str | None] = mapped_column(String(100), unique=True, nullable=True)
    source: Mapped[str] = mapped_column(String(20), default="mobile")
    created_at: Mapped[datetime] = mapped_column(default=utc_now)
    updated_at: Mapped[datetime] = mapped_column(default=utc_now, onupdate=utc_now)
    history: Mapped[list["RescueStatusHistory"]] = relationship(
        back_populates="rescue", cascade="all, delete-orphan"
    )


class RescueStatusHistory(Base):
    __tablename__ = "rescue_status_history"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    rescue_id: Mapped[str] = mapped_column(ForeignKey("rescues.id", ondelete="CASCADE"), index=True)
    status: Mapped[RescueStatus] = mapped_column(Enum(RescueStatus))
    note: Mapped[str | None] = mapped_column(Text, nullable=True)
    changed_by: Mapped[str | None] = mapped_column(String(100), nullable=True)
    created_at: Mapped[datetime] = mapped_column(default=utc_now)
    rescue: Mapped[Rescue] = relationship(back_populates="history")

