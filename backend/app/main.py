import json
import hashlib
import hmac
import math
import csv
import io
import httpx
from collections import defaultdict
from time import monotonic
from datetime import datetime, timezone
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request, WebSocket, WebSocketDisconnect, UploadFile, File
from fastapi.responses import StreamingResponse
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import desc, func, or_, select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.database import (
    Base,
    engine,
    ensure_sqlite_ownership_columns,
    get_db,
    SessionLocal,
)
from app.models.rescue import Rescue, RescueStatus, RescueStatusHistory
from app.models.platform import (
    AdoptionListing,
    AdoptionApplication,
    AuditLog,
    AnimalRecord,
    Appointment,
    ChatMessage,
    Conversation,
    DonationCampaign,
    DonationRecord,
    Hospital,
    MediaAttachment,
    MedicalRecord,
    Notification,
    Organization,
    PushDeviceToken,
    SupportTicket,
    RescueAssignment,
    SavedLocation,
    User,
    UserRole,
    Volunteer,
    Veterinarian,
)
from app.schemas.rescue import RescueCreate, RescueHistoryOut, RescueOut, RescueStatusUpdate
from app.schemas.notifications import PushDeviceTokenDelete, PushDeviceTokenIn
from app.schemas.auth import FirebaseProfileSyncIn
from app.schemas.admin import (
    AdminRescueAssignmentUpdate,
    AdminRescueEscalation,
    AdminUserUpdate,
    AdminVerificationUpdate,
)

settings = get_settings()
settings.validate_production()
Base.metadata.create_all(bind=engine)
ensure_sqlite_ownership_columns()

RESCUE_ALLOWED_TRANSITIONS = {
    RescueStatus.SUBMITTED: {RescueStatus.UNDER_REVIEW, RescueStatus.CANCELLED},
    RescueStatus.UNDER_REVIEW: {
        RescueStatus.NGO_NOTIFIED,
        RescueStatus.REJECTED,
        RescueStatus.CANCELLED,
    },
    RescueStatus.NGO_NOTIFIED: {
        RescueStatus.ACCEPTED,
        RescueStatus.REJECTED,
    },
    RescueStatus.ACCEPTED: {
        RescueStatus.VOLUNTEER_ASSIGNED,
        RescueStatus.CANCELLED,
    },
    RescueStatus.VOLUNTEER_ASSIGNED: {
        RescueStatus.EN_ROUTE,
        RescueStatus.CANCELLED,
    },
    RescueStatus.EN_ROUTE: {RescueStatus.ARRIVED, RescueStatus.CANCELLED},
    RescueStatus.ARRIVED: {RescueStatus.RESCUED, RescueStatus.CANCELLED},
    RescueStatus.RESCUED: {
        RescueStatus.HOSPITAL_ADMITTED,
        RescueStatus.REHABILITATED,
        RescueStatus.COMPLETED,
    },
    RescueStatus.HOSPITAL_ADMITTED: {
        RescueStatus.UNDER_TREATMENT,
        RescueStatus.RECOVERING,
        RescueStatus.CANCELLED,
    },
    RescueStatus.UNDER_TREATMENT: {
        RescueStatus.RECOVERING,
        RescueStatus.HOSPITAL_ADMITTED,
    },
    RescueStatus.RECOVERING: {
        RescueStatus.REHABILITATED,
        RescueStatus.COMPLETED,
    },
    RescueStatus.REHABILITATED: {RescueStatus.COMPLETED},
}

app = FastAPI(
    title="PawSOS API",
    version="1.0.0",
    description="Secure rescue operations API for the PawSOS platform.",
)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=[
        "Authorization",
        "Content-Type",
        "Idempotency-Key",
    ],
)

_rate_windows: dict[str, list[float]] = defaultdict(list)


@app.middleware("http")
async def rate_limit(request: Request, call_next):
    if request.url.path in {"/health", "/ready"}:
        return await call_next(request)
    key = request.client.host if request.client else "unknown"
    now = monotonic()
    window = [timestamp for timestamp in _rate_windows[key] if now - timestamp < 60]
    window.append(now)
    _rate_windows[key] = window
    if len(window) > 120:
        raise HTTPException(429, "Too many requests")
    return await call_next(request)


@app.middleware("http")
async def security_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "DENY"
    response.headers["Referrer-Policy"] = "strict-origin-when-cross-origin"
    response.headers["Permissions-Policy"] = "geolocation=(self), camera=(self)"
    return response


def firebase_admin_app():
    if not settings.firebase_project_id or not settings.firebase_service_account_json:
        raise HTTPException(503, "Firebase Authentication is not configured")
    import firebase_admin
    from firebase_admin import credentials

    if not firebase_admin._apps:
        try:
            service_account = json.loads(settings.firebase_service_account_json)
            firebase_admin.initialize_app(
                credentials.Certificate(service_account),
                {"projectId": settings.firebase_project_id},
            )
        except (ValueError, json.JSONDecodeError) as error:
            raise HTTPException(
                503, "Firebase service account configuration is invalid"
            ) from error
    return firebase_admin.get_app()


def verify_firebase_id_token(authorization: str | None) -> dict:
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(401, "Firebase ID token required")
    firebase_app = firebase_admin_app()
    try:
        from firebase_admin import auth

        decoded = auth.verify_id_token(
            authorization.removeprefix("Bearer ").strip(),
            app=firebase_app,
        )
    except Exception as error:
        raise HTTPException(401, "Invalid Firebase ID token") from error
    if not decoded.get("uid"):
        raise HTTPException(401, "Invalid Firebase ID token")
    return decoded


def require_role(
    authorization: str | None = Header(default=None),
    db: Session = Depends(get_db),
):
    decoded = verify_firebase_id_token(authorization)
    uid = str(decoded["uid"])
    user = db.scalar(select(User).where(User.firebase_uid == uid))
    if user is None or not user.active:
        raise HTTPException(403, "Active Firebase profile required")
    return uid, user.role


def require_administrator(
    identity: tuple[str, UserRole] = Depends(require_role),
) -> tuple[str, UserRole]:
    if identity[1] != UserRole.ADMINISTRATOR:
        raise HTTPException(403, "Administrator role required")
    return identity


def notification_recipient_ids(
    identity: tuple[str, UserRole],
    db: Session,
) -> set[str]:
    uid, _ = identity
    user = db.scalar(select(User).where(User.firebase_uid == uid))
    if user is None:
        raise HTTPException(403, "Active Firebase profile required")
    return {uid, user.id}


def authenticated_user(
    identity: tuple[str, UserRole],
    db: Session,
) -> User:
    uid, _ = identity
    user = db.scalar(select(User).where(User.firebase_uid == uid))
    if user is None or not user.active:
        raise HTTPException(403, "Active Firebase profile required")
    return user


def rescue_out(rescue: Rescue) -> RescueOut:
    return RescueOut(
        id=rescue.id,
        public_id=rescue.public_id,
        reporter_id=rescue.reporter_id,
        animal=rescue.animal,
        emergency=rescue.emergency,
        location_text=rescue.location_text,
        latitude=rescue.latitude,
        longitude=rescue.longitude,
        status=rescue.status.value,
        created_at=rescue.created_at,
        updated_at=rescue.updated_at,
    )


def admin_user_out(user: User, db: Session) -> dict:
    volunteer = db.scalar(select(Volunteer).where(Volunteer.user_id == user.id))
    return {
        "id": user.id,
        "display_name": user.display_name or user.email,
        "email": user.email,
        "role": user.role.value,
        "active": user.active,
        "created_at": user.created_at,
        "verification_status": volunteer.verification_status if volunteer else None,
        "profile_photo": None,
    }


def audit_admin_action(
    db: Session,
    *,
    actor_uid: str,
    action: str,
    resource_type: str,
    resource_id: str | None,
    details: dict,
) -> None:
    db.add(
        AuditLog(
            actor_id=actor_uid,
            action=action,
            resource_type=resource_type,
            resource_id=resource_id,
            details=json.dumps(details, sort_keys=True),
        )
    )


@app.post(f"{settings.api_prefix}/auth/firebase/sync")
def sync_firebase_profile(
    authorization: str | None = Header(default=None),
    payload: FirebaseProfileSyncIn | None = None,
    db: Session = Depends(get_db),
):
    decoded = verify_firebase_id_token(authorization)

    uid = str(decoded["uid"])
    email = str(decoded.get("email") or "")
    if not email:
        raise HTTPException(422, "The Firebase account does not provide an email")

    user = db.scalar(select(User).where(User.firebase_uid == uid))
    if user is None:
        user = db.scalar(select(User).where(User.email == email))
        if user is not None and not decoded.get("email_verified"):
            raise HTTPException(
                403, "Verify your Firebase email before linking this profile"
            )
    if user is not None and not user.active:
        raise HTTPException(403, "This Firebase profile is inactive")
    if user is not None and user.role == UserRole.ADMINISTRATOR:
        if not decoded.get("email_verified"):
            raise HTTPException(
                403, "Verify the administrator Firebase email before signing in"
            )
    if user is None:
        requested_role = payload.role if payload else None
        if requested_role == UserRole.ADMINISTRATOR:
            raise HTTPException(
                403, "Administrator accounts must be provisioned by an administrator"
            )
        user = User(
            firebase_uid=uid,
            email=email,
            role=requested_role or UserRole.CITIZEN,
        )
    user.firebase_uid = uid
    user.email = email
    user.display_name = (
        payload.display_name
        if payload and payload.display_name
        else decoded.get("name") or user.display_name
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return {
        "id": user.id,
        "email": user.email,
        "display_name": user.display_name,
        "role": user.role.value,
        "firebase_uid": user.firebase_uid,
        "email_verified": bool(decoded.get("email_verified")),
    }


@app.get(f"{settings.api_prefix}/users/me")
def get_current_profile(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    try:
        preferences = json.loads(user.notification_preferences)
    except (json.JSONDecodeError, TypeError):
        preferences = {"push": True, "in_app": True}
    return {
        "id": user.id,
        "email": user.email,
        "display_name": user.display_name,
        "profile_photo_url": user.profile_photo_url,
        "notification_preferences": preferences,
        "role": user.role.value,
        "active": user.active,
        "created_at": user.created_at,
    }


@app.patch(f"{settings.api_prefix}/users/me")
def update_current_profile(
    display_name: str | None = None,
    profile_photo_url: str | None = None,
    push_notifications: bool | None = None,
    in_app_notifications: bool | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    if display_name is not None:
        display_name = display_name.strip()
        if len(display_name) > 200:
            raise HTTPException(422, "Display name is too long")
        user.display_name = display_name or None
    if profile_photo_url is not None:
        if profile_photo_url.strip() and not profile_photo_url.strip().startswith("https://"):
            raise HTTPException(422, "Profile photo must use HTTPS")
        user.profile_photo_url = profile_photo_url.strip() or None
    try:
        preferences = json.loads(user.notification_preferences)
    except (json.JSONDecodeError, TypeError):
        preferences = {"push": True, "in_app": True}
    if push_notifications is not None:
        preferences["push"] = push_notifications
    if in_app_notifications is not None:
        preferences["in_app"] = in_app_notifications
    user.notification_preferences = json.dumps(preferences, sort_keys=True)
    db.add(user)
    db.commit()
    db.refresh(user)
    return {
        "id": user.id,
        "email": user.email,
        "display_name": user.display_name,
        "profile_photo_url": user.profile_photo_url,
        "notification_preferences": preferences,
        "role": user.role.value,
        "active": user.active,
    }


@app.post(f"{settings.api_prefix}/rescues/{{rescue_id}}/accept")
def accept_rescue(
    rescue_id: str,
    organization_id: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    actor_uid, role = identity
    if role not in {UserRole.NGO, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Only NGO or administrator roles may accept rescues")
    rescue = db.get(Rescue, rescue_id) or db.scalar(
        select(Rescue).where(Rescue.public_id == rescue_id)
    )
    if not rescue:
        raise HTTPException(404, "Rescue not found")
    if rescue.status not in {RescueStatus.SUBMITTED, RescueStatus.UNDER_REVIEW, RescueStatus.NGO_NOTIFIED}:
        raise HTTPException(409, "Rescue is no longer available for acceptance")
    existing = db.scalar(
        select(RescueAssignment).where(RescueAssignment.rescue_id == rescue.id)
    )
    if existing:
        raise HTTPException(409, "Rescue has already been assigned")
    organization = db.get(Organization, organization_id)
    if organization is None or not organization.active or organization.verification_status != "approved":
        raise HTTPException(409, "Select an active, approved rescue organization")
    if role == UserRole.NGO:
        user = db.scalar(select(User).where(User.firebase_uid == actor_uid))
        if (
            user is not None
            and organization.owner_user_id is not None
            and organization.owner_user_id != user.id
        ):
            raise HTTPException(403, "Organization belongs to another user")

    rescue.status = RescueStatus.ACCEPTED
    assignment = RescueAssignment(
        rescue_id=rescue.id,
        organization_id=organization_id,
        accepted_at=datetime.now(timezone.utc),
    )
    db.add(assignment)
    db.add(
        RescueStatusHistory(
            rescue_id=rescue.id,
            status=RescueStatus.ACCEPTED,
            changed_by=f"organization:{organization_id}",
        )
    )
    db.commit()
    db.refresh(rescue)
    return rescue_out(rescue)


@app.post(f"{settings.api_prefix}/rescues/{{rescue_id}}/assign-volunteer")
def assign_volunteer(
    rescue_id: str,
    volunteer_id: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    actor_uid, role = identity
    if role not in {UserRole.NGO, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Only NGO or administrator roles may assign volunteers")
    rescue = db.get(Rescue, rescue_id) or db.scalar(
        select(Rescue).where(Rescue.public_id == rescue_id)
    )
    if not rescue:
        raise HTTPException(404, "Rescue not found")
    assignment = db.scalar(
        select(RescueAssignment).where(RescueAssignment.rescue_id == rescue.id)
    )
    actor_user = authenticated_user(identity, db)
    if role == UserRole.VOLUNTEER:
        volunteer = db.scalar(select(Volunteer).where(Volunteer.user_id == actor_user.id))
        if (
            assignment is None
            or volunteer is None
            or assignment.volunteer_id != volunteer.id
        ):
            raise HTTPException(403, "Rescue is assigned to another volunteer")
    elif role == UserRole.NGO:
        organization = db.get(Organization, assignment.organization_id) if assignment else None
        if organization is None or organization.owner_user_id != actor_user.id:
            raise HTTPException(403, "Rescue is assigned to another organization")
    elif role == UserRole.HOSPITAL:
        hospital = db.scalar(select(Hospital).where(Hospital.owner_user_id == actor_user.id))
        if (
            assignment is None
            or hospital is None
            or assignment.hospital_id != hospital.id
        ):
            raise HTTPException(403, "Rescue is assigned to another hospital")
    elif role == UserRole.VETERINARIAN:
        veterinarian = db.scalar(
            select(Veterinarian).where(Veterinarian.user_id == actor_user.id)
        )
        if (
            assignment is None
            or veterinarian is None
            or assignment.veterinarian_id != veterinarian.id
        ):
            raise HTTPException(403, "Rescue is assigned to another veterinarian")
    if not assignment:
        raise HTTPException(409, "An organization must accept the rescue before assignment")
    volunteer = db.get(Volunteer, volunteer_id)
    volunteer_user = db.get(User, volunteer.user_id) if volunteer else None
    if (
        volunteer is None
        or volunteer_user is None
        or not volunteer.available
        or volunteer.verification_status != "approved"
        or not volunteer_user.active
    ):
        raise HTTPException(409, "Select an active, verified, available volunteer")
    if role == UserRole.NGO:
        organization = db.get(Organization, assignment.organization_id)
        ngo_user = db.scalar(select(User).where(User.firebase_uid == actor_uid))
        if organization is None or ngo_user is None or organization.owner_user_id != ngo_user.id:
            raise HTTPException(403, "Rescue belongs to another organization")
    assignment.volunteer_id = volunteer_id
    rescue.status = RescueStatus.VOLUNTEER_ASSIGNED
    db.add(
        RescueStatusHistory(
            rescue_id=rescue.id,
            status=RescueStatus.VOLUNTEER_ASSIGNED,
            changed_by=f"volunteer:{volunteer_id}",
        )
    )
    db.commit()
    db.refresh(rescue)
    return rescue_out(rescue)


@app.get("/health")
def health():
    return {"status": "ok", "service": "pawsos-api"}


@app.get("/ready")
def ready(db: Session = Depends(get_db)):
    db.execute(select(1))
    return {"status": "ready", "database": "connected"}


@app.get(f"{settings.api_prefix}/integrations/status")
def integration_status():
    return {
        "firebase": bool(settings.firebase_project_id and settings.firebase_service_account_json),
        "cloudinary": bool(settings.cloudinary_cloud_name and settings.cloudinary_api_key and settings.cloudinary_api_secret),
        "razorpay": bool(settings.razorpay_key_id and settings.razorpay_key_secret),
        "resend": bool(settings.resend_api_key and settings.smtp_from),
        "redis": bool(settings.redis_url),
        "maps": bool(settings.map_provider_url or settings.geocoding_provider_url or settings.routing_provider_url),
        "ai": bool(settings.ai_model_path),
    }


@app.post(f"{settings.api_prefix}/payments/verify")
def verify_razorpay_payment(
    order_id: str,
    payment_id: str,
    signature: str,
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if not settings.razorpay_key_secret:
        raise HTTPException(503, "Razorpay Test Mode secret is not configured")
    expected = hmac.new(
        settings.razorpay_key_secret.encode("utf-8"),
        f"{order_id}|{payment_id}".encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    if not hmac.compare_digest(expected, signature.strip()):
        raise HTTPException(401, "Invalid Razorpay payment signature")
    db = SessionLocal()
    try:
        actor_uid, role = identity
        actor = db.scalar(select(User).where(User.firebase_uid == actor_uid))
        if actor is None:
            raise HTTPException(403, "Active PawSOS profile required")
        record = db.scalar(
            select(DonationRecord).where(
                DonationRecord.provider_order_id == order_id
            )
        )
        if record is None:
            raise HTTPException(404, "Registered donation order not found")
        if role != UserRole.ADMINISTRATOR and record.user_id != actor.id:
            raise HTTPException(403, "Donation belongs to another user")
        if record.status == "verified":
            return {
                "verified": True,
                "donation_id": record.id,
                "status": record.status,
            }
        record.provider_payment_id = payment_id
        record.status = "verified"
        campaign = db.get(DonationCampaign, record.campaign_id)
        if campaign:
            campaign.raised_amount = float(campaign.raised_amount or 0) + float(
                record.amount
            )
        db.add(
            AuditLog(
                action="donation.verified",
                resource_type="donation",
                resource_id=record.id,
                details=json.dumps(
                    {"order_id": order_id, "payment_id": payment_id},
                    sort_keys=True,
                ),
            )
        )
        db.commit()
        db.refresh(record)
        return {
            "verified": True,
            "donation_id": record.id,
            "status": record.status,
        }
    finally:
        db.close()


@app.post(f"{settings.api_prefix}/payments/webhook")
async def razorpay_payment_webhook(
    request: Request,
    x_razorpay_signature: str | None = Header(default=None),
):
    if not settings.razorpay_webhook_secret:
        raise HTTPException(503, "Razorpay webhook secret is not configured")
    raw_body = await request.body()
    expected = hmac.new(
        settings.razorpay_webhook_secret.encode("utf-8"),
        raw_body,
        hashlib.sha256,
    ).hexdigest()
    signature = (x_razorpay_signature or "").strip()
    if not signature or not hmac.compare_digest(expected, signature):
        raise HTTPException(401, "Invalid Razorpay webhook signature")
    try:
        payload = json.loads(raw_body.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise HTTPException(400, "Invalid Razorpay webhook payload") from error

    event = str(payload.get("event") or "")
    entity = (
        payload.get("payload", {})
        .get("payment", {})
        .get("entity", {})
        if isinstance(payload.get("payload"), dict)
        else {}
    )
    order_id = entity.get("order_id")
    payment_id = entity.get("id")
    db = SessionLocal()
    try:
        record = (
            db.scalar(
                select(DonationRecord).where(
                    DonationRecord.provider_order_id == str(order_id)
                )
            )
            if order_id
            else None
        )
        if record is None:
            return {"accepted": True, "recorded": False}
        if event in {"payment.failed", "payment.cancelled"}:
            record.status = "failed"
            record.provider_payment_id = str(payment_id) if payment_id else None
        elif event in {"payment.authorized", "payment.pending"}:
            record.status = "pending"
            record.provider_payment_id = str(payment_id) if payment_id else None
        elif event in {"payment.captured", "payment.verified"}:
            if record.status != "verified":
                record.status = "verified"
                record.provider_payment_id = (
                    str(payment_id) if payment_id else record.provider_payment_id
                )
                campaign = db.get(DonationCampaign, record.campaign_id)
                if campaign:
                    campaign.raised_amount = float(
                        campaign.raised_amount or 0
                    ) + float(record.amount)
        db.commit()
        return {"accepted": True, "recorded": True}
    finally:
        db.close()


@app.post(f"{settings.api_prefix}/rescues", response_model=RescueOut, status_code=201)
def create_rescue(
    payload: RescueCreate,
    request: Request,
    db: Session = Depends(get_db),
    authorization: str | None = Header(default=None),
    idempotency_key: str | None = Header(default=None, alias="Idempotency-Key"),
):
    if idempotency_key:
        existing = db.scalar(select(Rescue).where(Rescue.idempotency_key == idempotency_key))
        if existing:
            return rescue_out(existing)

    from secrets import token_hex
    reporter_id = None
    if authorization:
        try:
            decoded = verify_firebase_id_token(authorization)
            reporter = db.scalar(
                select(User).where(User.firebase_uid == str(decoded["uid"]))
            )
            if reporter is not None and reporter.active:
                reporter_id = reporter.id
        except HTTPException:
            raise

    rescue = Rescue(
        public_id=f"PS-{token_hex(4).upper()}",
        reporter_id=reporter_id,
        animal=payload.animal,
        emergency=payload.emergency,
        location_text=payload.location_text,
        latitude=payload.latitude,
        longitude=payload.longitude,
        idempotency_key=idempotency_key,
        source=payload.source,
    )
    db.add(rescue)
    db.flush()
    db.add(RescueStatusHistory(rescue_id=rescue.id, status=RescueStatus.SUBMITTED, changed_by="citizen"))
    db.commit()
    # Create in-app work notifications for approved organizations and available volunteers.
    approved_organizations = db.scalars(
        select(Organization).where(
            Organization.active.is_(True),
            Organization.verification_status == "approved",
        )
    ).all()
    for organization in approved_organizations:
        if organization.owner_user_id:
            db.add(
                Notification(
                    recipient_id=organization.owner_user_id,
                    title="New rescue request",
                    body=f"{rescue.public_id} requires rescue coordination.",
                    category="rescue",
                )
            )
    available_volunteers = db.execute(
        select(Volunteer, User)
        .join(User, User.id == Volunteer.user_id)
        .where(
            Volunteer.available.is_(True),
            Volunteer.verification_status == "approved",
            User.active.is_(True),
        )
    ).all()
    for volunteer, user in available_volunteers:
        db.add(
            Notification(
                recipient_id=user.id,
                title="New rescue request",
                body=f"{rescue.public_id} may require volunteer response.",
                category="rescue",
            )
        )
    db.commit()
    db.refresh(rescue)
    return rescue_out(rescue)


@app.get(f"{settings.api_prefix}/rescues", response_model=list[RescueOut])
def list_rescues(
    db: Session = Depends(get_db),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    authorization: str | None = Header(default=None),
):
    statement = select(Rescue)
    if authorization:
        try:
            decoded = verify_firebase_id_token(authorization)
            user = db.scalar(
                select(User).where(User.firebase_uid == str(decoded["uid"]))
            )
            if user:
                if user.role == UserRole.CITIZEN:
                    statement = statement.where(Rescue.reporter_id == user.id)
                elif user.role == UserRole.VOLUNTEER:
                    volunteer = db.scalar(
                        select(Volunteer).where(Volunteer.user_id == user.id)
                    )
                    if volunteer:
                        rescue_ids = [
                            item.rescue_id
                            for item in db.scalars(
                                select(RescueAssignment).where(
                                    RescueAssignment.volunteer_id == volunteer.id
                                )
                            ).all()
                        ]
                        statement = (
                            statement.where(Rescue.id.in_(rescue_ids))
                            if rescue_ids
                            else statement.where(Rescue.id == "__none__")
                        )
                elif user.role == UserRole.NGO:
                    organizations = db.scalars(
                        select(Organization).where(
                            Organization.owner_user_id == user.id
                        )
                    ).all()
                    organization_ids = [item.id for item in organizations]
                    rescue_ids = [
                        item.rescue_id
                        for item in db.scalars(
                            select(RescueAssignment).where(
                                RescueAssignment.organization_id.in_(organization_ids)
                            )
                        ).all()
                    ] if organization_ids else []
                    incoming_statement = Rescue.status.in_({
                        RescueStatus.SUBMITTED,
                        RescueStatus.UNDER_REVIEW,
                        RescueStatus.NGO_NOTIFIED,
                    })
                    if rescue_ids:
                        statement = statement.where(
                            or_(Rescue.id.in_(rescue_ids), incoming_statement)
                        )
                    else:
                        statement = statement.where(incoming_statement)
        except HTTPException:
            raise
    rescues = db.scalars(
        statement.order_by(desc(Rescue.created_at)).limit(limit).offset(offset)
    ).all()
    return [rescue_out(rescue) for rescue in rescues]


@app.get(f"{settings.api_prefix}/rescues/{{rescue_id}}", response_model=RescueOut)
def get_rescue(
    rescue_id: str,
    db: Session = Depends(get_db),
    authorization: str | None = Header(default=None),
):
    rescue = db.get(Rescue, rescue_id)
    if not rescue:
        rescue = db.scalar(select(Rescue).where(Rescue.public_id == rescue_id))
    if not rescue:
        raise HTTPException(404, "Rescue not found")
    assignment = db.scalar(
        select(RescueAssignment).where(RescueAssignment.rescue_id == rescue.id)
    )
    if authorization:
        try:
            decoded = verify_firebase_id_token(authorization)
            actor_user = db.scalar(
                select(User).where(User.firebase_uid == str(decoded["uid"]))
            )
        except HTTPException:
            raise
        if actor_user:
            if actor_user.role == UserRole.CITIZEN:
                if rescue.reporter_id != actor_user.id:
                    raise HTTPException(403, "Rescue belongs to another citizen")
            elif actor_user.role == UserRole.VOLUNTEER:
                volunteer = db.scalar(
                    select(Volunteer).where(Volunteer.user_id == actor_user.id)
                )
                if (
                    assignment is None
                    or volunteer is None
                    or assignment.volunteer_id != volunteer.id
                ):
                    raise HTTPException(403, "Rescue is assigned to another volunteer")
            elif actor_user.role == UserRole.NGO:
                if assignment is None:
                    raise HTTPException(403, "Organization assignment required")
                organization = db.get(Organization, assignment.organization_id)
                if organization is None or organization.owner_user_id != actor_user.id:
                    raise HTTPException(403, "Rescue is assigned to another organization")
    return rescue_out(rescue)


@app.get(f"{settings.api_prefix}/rescues/{{rescue_id}}/history", response_model=list[RescueHistoryOut])
def rescue_history(rescue_id: str, db: Session = Depends(get_db)):
    rescue = db.get(Rescue, rescue_id)
    if not rescue:
        rescue = db.scalar(select(Rescue).where(Rescue.public_id == rescue_id))
    if not rescue:
        raise HTTPException(404, "Rescue not found")
    history = db.scalars(
        select(RescueStatusHistory)
        .where(RescueStatusHistory.rescue_id == rescue.id)
        .order_by(RescueStatusHistory.created_at)
    ).all()
    return [
        RescueHistoryOut(
            status=item.status.value,
            note=item.note,
            changed_by=item.changed_by,
            created_at=item.created_at,
        )
        for item in history
    ]


@app.get(f"{settings.api_prefix}/volunteer/rescues")
def volunteer_rescues(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    if identity[1] not in {UserRole.VOLUNTEER, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Volunteer or administrator role required")
    volunteer = db.scalar(select(Volunteer).where(Volunteer.user_id == user.id))
    if volunteer is None:
        return []
    assignments = db.scalars(
        select(RescueAssignment).where(RescueAssignment.volunteer_id == volunteer.id)
    ).all()
    rescue_ids = [item.rescue_id for item in assignments]
    if not rescue_ids:
        return []
    rescues = db.scalars(
        select(Rescue).where(Rescue.id.in_(rescue_ids)).order_by(desc(Rescue.created_at))
    ).all()
    return [rescue_out(rescue) for rescue in rescues]


@app.patch(f"{settings.api_prefix}/rescues/{{rescue_id}}/status", response_model=RescueOut)
def update_rescue_status(
    rescue_id: str,
    payload: RescueStatusUpdate,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    actor_uid, role = identity
    if role not in {UserRole.NGO, UserRole.VOLUNTEER, UserRole.HOSPITAL, UserRole.VETERINARIAN, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Role is not authorized to update rescue status")
    rescue = db.get(Rescue, rescue_id)
    if not rescue:
        rescue = db.scalar(select(Rescue).where(Rescue.public_id == rescue_id))
    if not rescue:
        raise HTTPException(404, "Rescue not found")
    assignment = db.scalar(
        select(RescueAssignment).where(RescueAssignment.rescue_id == rescue.id)
    )
    try:
        new_status = RescueStatus(payload.status.upper())
    except ValueError:
        raise HTTPException(422, "Invalid rescue status")

    if new_status == RescueStatus.CANCELLED and not (
        payload.note and payload.note.strip()
    ):
        raise HTTPException(422, "A cancellation reason is required")
    if new_status == rescue.status:
        return rescue_out(rescue)
    if new_status not in RESCUE_ALLOWED_TRANSITIONS.get(rescue.status, set()):
        raise HTTPException(409, f"Cannot transition {rescue.status.value} to {new_status.value}")

    previous_status = rescue.status
    rescue.status = new_status
    db.add(
        RescueStatusHistory(
            rescue_id=rescue.id,
            status=new_status,
            note=payload.note,
            changed_by=actor_uid,
        )
    )
    recipients = set()
    if rescue.reporter_id:
        recipients.add(rescue.reporter_id)
    if assignment and assignment.volunteer_id:
        volunteer = db.get(Volunteer, assignment.volunteer_id)
        if volunteer:
            recipients.add(volunteer.user_id)
    if assignment:
        organization = db.get(Organization, assignment.organization_id)
        if organization and organization.owner_user_id:
            recipients.add(organization.owner_user_id)
    for recipient_id in recipients:
        db.add(
            Notification(
                recipient_id=recipient_id,
                title="Rescue status updated",
                body=f"{rescue.public_id} is now {new_status.value}.",
                category="rescue",
            )
        )
    if role == UserRole.ADMINISTRATOR:
        audit_admin_action(
            db,
            actor_uid=actor_uid,
            action="rescue.status_updated",
            resource_type="rescue",
            resource_id=rescue.id,
            details={
                "before": previous_status.value,
                "after": new_status.value,
                "note": payload.note,
            },
        )
    db.commit()
    db.refresh(rescue)
    return rescue_out(rescue)


@app.post(f"{settings.api_prefix}/adoptions", status_code=201)
def create_adoption_listing(
    title: str,
    animal_type: str,
    description: str,
    organization_id: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if identity[1] not in {UserRole.NGO, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "NGO or administrator role required")
    organization = db.get(Organization, organization_id)
    if organization is None or organization.verification_status != "approved":
        raise HTTPException(409, "Select an approved organization")
    if identity[1] == UserRole.NGO:
        user = authenticated_user(identity, db)
        if organization.owner_user_id != user.id:
            raise HTTPException(403, "Organization belongs to another applicant")
    listing = AdoptionListing(
        title=title,
        animal_type=animal_type,
        description=description,
        organization_id=organization_id,
    )
    db.add(listing)
    db.commit()
    db.refresh(listing)
    return {
        "id": listing.id,
        "title": listing.title,
        "animal_type": listing.animal_type,
        "description": listing.description,
        "organization_id": listing.organization_id,
        "available": listing.available,
        "created_at": listing.created_at,
    }


@app.get(f"{settings.api_prefix}/adoptions")
def list_adoption_listings(
    animal_type: str | None = None,
    available: bool | None = True,
    db: Session = Depends(get_db),
):
    statement = select(AdoptionListing)
    if animal_type:
        statement = statement.where(AdoptionListing.animal_type == animal_type)
    if available is not None:
        statement = statement.where(AdoptionListing.available == available)
    listings = db.scalars(statement.order_by(desc(AdoptionListing.created_at))).all()
    return [
        {
            "id": item.id,
            "title": item.title,
            "animal_type": item.animal_type,
            "description": item.description,
            "organization_id": item.organization_id,
            "available": item.available,
            "created_at": item.created_at,
        }
        for item in listings
    ]


@app.get(f"{settings.api_prefix}/donation-campaigns")
def list_donation_campaigns(
    active: bool | None = True,
    db: Session = Depends(get_db),
):
    statement = select(DonationCampaign)
    if active is not None:
        statement = statement.where(DonationCampaign.active.is_(active))
    campaigns = db.scalars(
        statement.order_by(desc(DonationCampaign.created_at))
    ).all()
    return [
        {
            "id": campaign.id,
            "title": campaign.title,
            "target_amount": campaign.target_amount,
            "raised_amount": campaign.raised_amount,
            "active": campaign.active,
            "created_at": campaign.created_at,
        }
        for campaign in campaigns
    ]


@app.post(f"{settings.api_prefix}/donation-campaigns", status_code=201)
def create_donation_campaign(
    title: str,
    target_amount: float = Query(gt=0),
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_administrator),
):
    campaign = DonationCampaign(
        title=title.strip(),
        target_amount=target_amount,
        raised_amount=0,
        active=True,
    )
    db.add(campaign)
    db.flush()
    audit_admin_action(
        db,
        actor_uid=identity[0],
        action="campaign.created",
        resource_type="donation_campaign",
        resource_id=campaign.id,
        details={"title": campaign.title, "target_amount": target_amount},
    )
    db.commit()
    db.refresh(campaign)
    return {
        "id": campaign.id,
        "title": campaign.title,
        "target_amount": campaign.target_amount,
        "raised_amount": campaign.raised_amount,
        "active": campaign.active,
    }


@app.post(f"{settings.api_prefix}/donation-campaigns/{{campaign_id}}/orders", status_code=201)
def register_donation_order(
    campaign_id: str,
    amount: float = Query(gt=0),
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    campaign = db.get(DonationCampaign, campaign_id)
    if campaign is None or not campaign.active:
        raise HTTPException(404, "Donation campaign unavailable")
    user = authenticated_user(identity, db)
    from secrets import token_hex

    order_id = f"test_order_{token_hex(10)}"
    record = DonationRecord(
        campaign_id=campaign.id,
        user_id=user.id,
        provider_order_id=order_id,
        amount=amount,
        status="created",
    )
    db.add(record)
    db.commit()
    db.refresh(record)
    return {
        "donation_id": record.id,
        "order_id": record.provider_order_id,
        "amount": record.amount,
        "test_mode": True,
        "payment_secret_configured": bool(settings.razorpay_key_secret),
    }


@app.get(f"{settings.api_prefix}/donations")
def donation_history(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    statement = select(DonationRecord)
    if identity[1] != UserRole.ADMINISTRATOR:
        statement = statement.where(DonationRecord.user_id == user.id)
    records = db.scalars(
        statement.order_by(desc(DonationRecord.created_at))
    ).all()
    return [
        {
            "id": record.id,
            "campaign_id": record.campaign_id,
            "provider_order_id": record.provider_order_id,
            "provider_payment_id": record.provider_payment_id,
            "amount": record.amount,
            "status": record.status,
            "created_at": record.created_at,
        }
        for record in records
    ]


@app.post(f"{settings.api_prefix}/support-tickets", status_code=201)
def create_support_ticket(
    subject: str,
    message: str,
    category: str = "support",
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if not subject.strip() or not message.strip():
        raise HTTPException(422, "Subject and message are required")
    user = authenticated_user(identity, db)
    ticket = SupportTicket(
        user_id=user.id,
        subject=subject.strip(),
        message=message.strip(),
        category=category.strip() or "support",
    )
    db.add(ticket)
    db.commit()
    db.refresh(ticket)
    return {
        "id": ticket.id,
        "subject": ticket.subject,
        "category": ticket.category,
        "status": ticket.status,
        "created_at": ticket.created_at,
    }


@app.get(f"{settings.api_prefix}/support-tickets")
def list_support_tickets(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    statement = select(SupportTicket)
    if identity[1] != UserRole.ADMINISTRATOR:
        statement = statement.where(SupportTicket.user_id == user.id)
    tickets = db.scalars(
        statement.order_by(desc(SupportTicket.created_at))
    ).all()
    return [
        {
            "id": ticket.id,
            "subject": ticket.subject,
            "message": ticket.message,
            "category": ticket.category,
            "status": ticket.status,
            "created_at": ticket.created_at,
        }
        for ticket in tickets
    ]


@app.patch(f"{settings.api_prefix}/support-tickets/{{ticket_id}}")
def update_support_ticket(
    ticket_id: str,
    status: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_administrator),
):
    if status not in {"open", "pending", "resolved", "closed"}:
        raise HTTPException(422, "Invalid support ticket status")
    ticket = db.get(SupportTicket, ticket_id)
    if ticket is None:
        raise HTTPException(404, "Support ticket not found")
    ticket.status = status
    audit_admin_action(
        db,
        actor_uid=identity[0],
        action="support_ticket.status_updated",
        resource_type="support_ticket",
        resource_id=ticket.id,
        details={"status": status},
    )
    db.commit()
    db.refresh(ticket)
    return {
        "id": ticket.id,
        "subject": ticket.subject,
        "category": ticket.category,
        "status": ticket.status,
        "created_at": ticket.created_at,
    }


@app.get(f"{settings.api_prefix}/admin/reports")
def admin_reports(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_administrator),
):
    rescue_by_status = db.execute(
        select(Rescue.status, func.count(Rescue.id))
        .group_by(Rescue.status)
        .order_by(Rescue.status)
    ).all()
    animal_distribution = db.execute(
        select(Rescue.animal, func.count(Rescue.id))
        .group_by(Rescue.animal)
        .order_by(desc(func.count(Rescue.id)))
    ).all()
    return {
        "rescue_status": [
            {"status": status.value, "count": count}
            for status, count in rescue_by_status
        ],
        "animal_distribution": [
            {"animal": animal, "count": count}
            for animal, count in animal_distribution
        ],
        "adoption_applications": db.scalar(
            select(func.count()).select_from(AdoptionApplication)
        )
        or 0,
        "verified_donations": db.scalar(
            select(func.count()).select_from(DonationRecord).where(
                DonationRecord.status == "verified"
            )
        )
        or 0,
        "audit_events": db.scalar(select(func.count()).select_from(AuditLog)) or 0,
    }


@app.get(f"{settings.api_prefix}/admin/reports/csv")
def admin_reports_csv(
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    buffer = io.StringIO()
    writer = csv.writer(buffer)
    writer.writerow(["rescue_public_id", "animal", "status", "location", "created_at"])
    rescues = db.scalars(
        select(Rescue).order_by(desc(Rescue.created_at))
    ).all()
    for rescue in rescues:
        writer.writerow(
            [
                rescue.public_id,
                rescue.animal,
                rescue.status.value,
                rescue.location_text or "",
                rescue.created_at.isoformat(),
            ]
        )
    buffer.seek(0)
    return StreamingResponse(
        iter([buffer.getvalue()]),
        media_type="text/csv",
        headers={
            "Content-Disposition": "attachment; filename=pawsos-rescue-report.csv"
        },
    )


@app.get(f"{settings.api_prefix}/admin/audit-logs")
def admin_audit_logs(
    limit: int = Query(default=100, ge=1, le=500),
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    logs = db.scalars(
        select(AuditLog).order_by(desc(AuditLog.created_at)).limit(limit)
    ).all()
    return [
        {
            "id": log.id,
            "actor_id": log.actor_id,
            "action": log.action,
            "resource_type": log.resource_type,
            "resource_id": log.resource_id,
            "details": log.details,
            "created_at": log.created_at,
        }
        for log in logs
    ]


@app.get(f"{settings.api_prefix}/notifications")
def list_notifications(
    unread_only: bool = False,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    recipients = notification_recipient_ids(identity, db)
    statement = select(Notification).where(Notification.recipient_id.in_(recipients))
    if unread_only:
        statement = statement.where(Notification.read.is_(False))
    items = db.scalars(statement.order_by(desc(Notification.created_at))).all()
    return [
        {
            "id": item.id,
            "title": item.title,
            "body": item.body,
            "category": item.category,
            "read": item.read,
            "created_at": item.created_at,
        }
        for item in items
    ]


@app.post(f"{settings.api_prefix}/notifications")
def create_notification(
    recipient_id: str,
    title: str,
    body: str,
    category: str = "general",
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    item = Notification(
        recipient_id=recipient_id,
        title=title,
        body=body,
        category=category,
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    target_user = db.get(User, recipient_id) or db.scalar(
        select(User).where(User.firebase_uid == recipient_id)
    )
    push_tokens = (
        db.scalars(
            select(PushDeviceToken).where(PushDeviceToken.user_id == target_user.id)
        ).all()
        if target_user
        else []
    )
    push_delivery = {"sent": 0, "failed": 0, "errors": []}
    if push_tokens:
        try:
            from firebase_admin import messaging

            firebase_app = firebase_admin_app()
            for device in push_tokens:
                try:
                    messaging.send(
                        messaging.Message(
                            notification=messaging.Notification(
                                title=title,
                                body=body,
                            ),
                            token=device.token,
                        ),
                        app=firebase_app,
                    )
                    push_delivery["sent"] += 1
                except Exception as error:
                    push_delivery["failed"] += 1
                    push_delivery["errors"].append(type(error).__name__)
        except HTTPException as error:
            push_delivery["failed"] = len(push_tokens)
            push_delivery["errors"].append(error.detail)
    return {
        "id": item.id,
        "recipient_id": item.recipient_id,
        "title": item.title,
        "body": item.body,
        "category": item.category,
        "read": item.read,
        "created_at": item.created_at,
        "push_delivery": push_delivery,
    }


@app.post(f"{settings.api_prefix}/notifications/device-token")
def register_push_device_token(
    payload: PushDeviceTokenIn,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    item = db.scalar(
        select(PushDeviceToken).where(PushDeviceToken.token == payload.token)
    )
    if item is None:
        item = PushDeviceToken(
            user_id=user.id,
            token=payload.token,
            platform=payload.platform,
        )
    else:
        item.user_id = user.id
        item.platform = payload.platform
    db.add(item)
    db.commit()
    return {"registered": True}


@app.post(f"{settings.api_prefix}/notifications/device-token/unregister")
def unregister_push_device_token(
    payload: PushDeviceTokenDelete,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    item = db.scalar(
        select(PushDeviceToken).where(
            PushDeviceToken.user_id == user.id,
            PushDeviceToken.token == payload.token,
        )
    )
    if item:
        db.delete(item)
        db.commit()
    return {"unregistered": item is not None}


@app.patch(f"{settings.api_prefix}/notifications/{{notification_id}}/read")
def mark_notification_read(
    notification_id: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    item = db.get(Notification, notification_id)
    if not item or item.recipient_id not in notification_recipient_ids(identity, db):
        raise HTTPException(404, "Notification not found")
    item.read = True
    db.commit()
    return {"id": item.id, "read": True}


@app.patch(f"{settings.api_prefix}/notifications/read-all")
def mark_all_notifications_read(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    recipients = notification_recipient_ids(identity, db)
    items = db.scalars(
        select(Notification).where(
            Notification.recipient_id.in_(recipients),
            Notification.read.is_(False),
        )
    ).all()
    for item in items:
        item.read = True
    db.commit()
    return {"updated": len(items)}


@app.get(f"{settings.api_prefix}/admin/analytics")
def analytics(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    _, role = identity
    if role != UserRole.ADMINISTRATOR:
        raise HTTPException(403, "Administrator role required")
    rescue_count = db.scalar(select(func.count()).select_from(Rescue)) or 0
    submitted_count = db.scalar(
        select(func.count()).select_from(Rescue).where(Rescue.status == RescueStatus.SUBMITTED)
    ) or 0
    user_count = db.scalar(select(func.count()).select_from(User)) or 0
    adoption_count = db.scalar(select(func.count()).select_from(AdoptionListing)) or 0
    notification_count = db.scalar(select(func.count()).select_from(Notification)) or 0
    active_count = db.scalar(
        select(func.count()).select_from(Rescue).where(
            Rescue.status.not_in([
                RescueStatus.COMPLETED,
                RescueStatus.CANCELLED,
                RescueStatus.REJECTED,
            ])
        )
    ) or 0
    completed_count = db.scalar(
        select(func.count()).select_from(Rescue).where(
            Rescue.status == RescueStatus.COMPLETED
        )
    ) or 0
    organization_count = db.scalar(select(func.count()).select_from(Organization)) or 0
    volunteer_count = db.scalar(select(func.count()).select_from(Volunteer)) or 0
    hospital_count = db.scalar(select(func.count()).select_from(Hospital)) or 0
    veterinarian_profile_count = (
        db.scalar(select(func.count()).select_from(Veterinarian)) or 0
    )
    application_count = db.scalar(
        select(func.count()).select_from(AdoptionApplication)
    ) or 0
    citizen_count = db.scalar(
        select(func.count()).select_from(User).where(User.role == UserRole.CITIZEN)
    ) or 0
    veterinarian_count = db.scalar(
        select(func.count()).select_from(User).where(
            User.role == UserRole.VETERINARIAN
        )
    ) or 0
    verified_volunteer_count = db.scalar(
        select(func.count()).select_from(Volunteer).where(
            Volunteer.verification_status == "approved"
        )
    ) or 0
    ngo_count = db.scalar(
        select(func.count()).select_from(Organization).where(
            func.lower(Organization.organization_type) == "ngo"
        )
    ) or 0
    verified_hospital_count = db.scalar(
        select(func.count()).select_from(Hospital).where(
            Hospital.verification_status == "approved"
        )
    ) or 0
    pending_verification_count = sum(
        db.scalar(
            select(func.count()).select_from(model).where(
                model.verification_status == "pending"
            )
        )
        or 0
        for model in (Volunteer, Veterinarian, Organization, Hospital)
    )
    cancelled_count = db.scalar(
        select(func.count()).select_from(Rescue).where(
            Rescue.status == RescueStatus.CANCELLED
        )
    ) or 0
    verified_donation_count = db.scalar(
        select(func.count()).select_from(DonationRecord).where(
            DonationRecord.status == "verified",
            DonationRecord.amount > 0,
            DonationRecord.campaign_id != "unknown",
        )
    ) or 0
    return {
        "rescues": rescue_count,
        "submitted_rescues": submitted_count,
        "active_rescues": active_count,
        "completed_rescues": completed_count,
        "cancelled_rescues": cancelled_count,
        "users": user_count,
        "citizens": citizen_count,
        "organizations": organization_count,
        "registered_ngos": ngo_count,
        "volunteers": volunteer_count,
        "verified_volunteers": verified_volunteer_count,
        "veterinarians": veterinarian_count,
        "veterinarian_profiles": veterinarian_profile_count,
        "hospitals": hospital_count,
        "verified_hospitals": verified_hospital_count,
        "pending_verifications": pending_verification_count,
        "adoption_applications": application_count,
        "adoption_listings": adoption_count,
        "verified_donations": verified_donation_count,
        "notifications": notification_count,
    }


@app.get(f"{settings.api_prefix}/admin/users")
def admin_list_users(
    q: str | None = None,
    role: UserRole | None = None,
    active: bool | None = None,
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    statement = select(User)
    filters = []
    if q and q.strip():
        pattern = f"%{q.strip()}%"
        filters.append(
            or_(User.email.ilike(pattern), User.display_name.ilike(pattern))
        )
    if role is not None:
        filters.append(User.role == role)
    if active is not None:
        filters.append(User.active.is_(active))
    if filters:
        statement = statement.where(*filters)
    total = db.scalar(select(func.count()).select_from(statement.subquery())) or 0
    users = db.scalars(
        statement.order_by(desc(User.created_at)).limit(limit).offset(offset)
    ).all()
    return {
        "items": [admin_user_out(user, db) for user in users],
        "total": total,
        "limit": limit,
        "offset": offset,
    }


@app.get(f"{settings.api_prefix}/admin/users/{{user_id}}")
def admin_get_user(
    user_id: str,
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(404, "User not found")
    return admin_user_out(user, db)


@app.patch(f"{settings.api_prefix}/admin/users/{{user_id}}")
def admin_update_user(
    user_id: str,
    payload: AdminUserUpdate,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_administrator),
):
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(404, "User not found")
    role_change = payload.role is not None and payload.role != user.role
    active_change = payload.active is not None and payload.active != user.active
    if not role_change and not active_change:
        return admin_user_out(user, db)
    if user.firebase_uid == identity[0] and (
        role_change or payload.active is False
    ):
        raise HTTPException(409, "Administrators cannot change their own access")
    removing_active_admin = (
        user.role == UserRole.ADMINISTRATOR
        and user.active
        and (payload.active is False or (role_change and payload.role != UserRole.ADMINISTRATOR))
    )
    if removing_active_admin:
        active_admins = db.scalar(
            select(func.count()).select_from(User).where(
                User.role == UserRole.ADMINISTRATOR,
                User.active.is_(True),
            )
        ) or 0
        if active_admins <= 1:
            raise HTTPException(409, "Cannot remove the last active administrator")

    before = {"active": user.active, "role": user.role.value}
    if payload.active is not None:
        user.active = payload.active
    if payload.role is not None:
        user.role = payload.role
    audit_admin_action(
        db,
        actor_uid=identity[0],
        action="user.access_updated",
        resource_type="user",
        resource_id=user.id,
        details={
            "before": before,
            "after": {"active": user.active, "role": user.role.value},
        },
    )
    db.commit()
    db.refresh(user)
    return admin_user_out(user, db)


@app.get(f"{settings.api_prefix}/admin/verifications")
def admin_list_verifications(
    entity_type: str = "all",
    status: str | None = "pending",
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    if entity_type not in {
        "all",
        "volunteer",
        "veterinarian",
        "organization",
        "hospital",
    }:
        raise HTTPException(422, "Invalid verification type")
    if status not in {None, "pending", "approved", "rejected"}:
        raise HTTPException(422, "Invalid verification status")
    items = []
    if entity_type in {"all", "volunteer"}:
        statement = select(Volunteer, User).join(User, User.id == Volunteer.user_id)
        if status:
            statement = statement.where(Volunteer.verification_status == status)
        for volunteer, user in db.execute(statement).all():
            items.append(
                {
                    "id": volunteer.id,
                    "type": "volunteer",
                    "status": volunteer.verification_status,
                    "applicant": {
                        "id": user.id,
                        "name": user.display_name or user.email,
                        "email": user.email,
                    },
                    "organization_id": volunteer.organization_id,
                    "submitted_at": volunteer.created_at,
                    "documents": _verification_documents(
                        db, "volunteer_verification", volunteer.id
                    ),
                }
            )
    if entity_type in {"all", "veterinarian"}:
        statement = select(Veterinarian, User).join(
            User, User.id == Veterinarian.user_id
        )
        if status:
            statement = statement.where(
                Veterinarian.verification_status == status
            )
        for veterinarian, user in db.execute(statement).all():
            items.append(
                {
                    "id": veterinarian.id,
                    "type": "veterinarian",
                    "status": veterinarian.verification_status,
                    "applicant": {
                        "id": user.id,
                        "name": user.display_name or user.email,
                        "email": user.email,
                    },
                    "hospital_id": veterinarian.hospital_id,
                    "submitted_at": veterinarian.created_at,
                    "documents": _verification_documents(
                        db,
                        "veterinarian_verification",
                        veterinarian.id,
                    ),
                }
            )
    if entity_type in {"all", "organization"}:
        statement = select(Organization)
        if status:
            statement = statement.where(Organization.verification_status == status)
        for item in db.scalars(statement).all():
            items.append(
                {
                    "id": item.id,
                    "type": "organization",
                    "name": item.name,
                    "organization_type": item.organization_type,
                    "status": item.verification_status,
                    "applicant": (
                        {
                            "id": owner.id,
                            "name": owner.display_name or owner.email,
                            "email": owner.email,
                        }
                        if (owner := db.get(User, item.owner_user_id))
                        else None
                    ),
                    "submitted_at": item.created_at,
                    "documents": _verification_documents(
                        db, "organization_verification", item.id
                    ),
                }
            )
    if entity_type in {"all", "hospital"}:
        statement = select(Hospital)
        if status:
            statement = statement.where(Hospital.verification_status == status)
        for item in db.scalars(statement).all():
            items.append(
                {
                    "id": item.id,
                    "type": "hospital",
                    "name": item.name,
                    "status": item.verification_status,
                    "applicant": (
                        {
                            "id": owner.id,
                            "name": owner.display_name or owner.email,
                            "email": owner.email,
                        }
                        if (owner := db.get(User, item.owner_user_id))
                        else None
                    ),
                    "submitted_at": item.created_at,
                    "documents": _verification_documents(
                        db, "hospital_verification", item.id
                    ),
                }
            )
    items.sort(key=lambda item: item["submitted_at"], reverse=True)
    return {
        "items": items[offset : offset + limit],
        "total": len(items),
        "limit": limit,
        "offset": offset,
    }


def _verification_documents(
    db: Session,
    resource_type: str,
    resource_id: str,
) -> list[dict]:
    attachments = db.scalars(
        select(MediaAttachment).where(
            MediaAttachment.resource_type == resource_type,
            MediaAttachment.resource_id == resource_id,
        )
    ).all()
    return [
        {
            "id": item.id,
            "name": item.original_name,
            "mime_type": item.mime_type,
            "url": item.secure_url,
            "uploaded_at": item.created_at,
        }
        for item in attachments
    ]


@app.patch(
    f"{settings.api_prefix}/admin/verifications/{{entity_type}}/{{entity_id}}"
)
def admin_review_verification(
    entity_type: str,
    entity_id: str,
    payload: AdminVerificationUpdate,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_administrator),
):
    if entity_type == "volunteer":
        item = db.get(Volunteer, entity_id)
        if item is None:
            raise HTTPException(404, "Volunteer application not found")
        previous_status = item.verification_status
        user = db.get(User, item.user_id)
        if user is None:
            raise HTTPException(409, "Volunteer application has no user profile")
        if payload.status == "approved":
            if not user.active:
                raise HTTPException(409, "Cannot approve an inactive account")
            user.role = UserRole.VOLUNTEER
        elif user.role == UserRole.VOLUNTEER:
            user.role = UserRole.CITIZEN
        item.verification_status = payload.status
        db.add(
            Notification(
                recipient_id=user.id,
                title="Volunteer verification update",
                body=(
                    "Your volunteer application was approved."
                    if payload.status == "approved"
                    else f"Your volunteer application was rejected: {payload.reason}"
                ),
                category="verification",
            )
        )
    elif entity_type == "veterinarian":
        item = db.get(Veterinarian, entity_id)
        if item is None:
            raise HTTPException(404, "Veterinarian application not found")
        previous_status = item.verification_status
        user = db.get(User, item.user_id)
        if user is None:
            raise HTTPException(409, "Veterinarian application has no user profile")
        if payload.status == "approved":
            if not user.active:
                raise HTTPException(409, "Cannot approve an inactive account")
            user.role = UserRole.VETERINARIAN
        elif user.role == UserRole.VETERINARIAN:
            user.role = UserRole.CITIZEN
        item.verification_status = payload.status
        db.add(
            Notification(
                recipient_id=user.id,
                title="Veterinarian verification update",
                body=(
                    "Your veterinarian application was approved."
                    if payload.status == "approved"
                    else f"Your veterinarian application was rejected: {payload.reason}"
                ),
                category="verification",
            )
        )
    elif entity_type == "organization":
        item = db.get(Organization, entity_id)
        if item is None:
            raise HTTPException(404, "Organization application not found")
        previous_status = item.verification_status
        item.verification_status = payload.status
        owner = db.get(User, item.owner_user_id) if item.owner_user_id else None
        if owner and payload.status == "approved":
            owner.role = UserRole.NGO
            db.add(
                Notification(
                    recipient_id=owner.id,
                    title="NGO verification approved",
                    body=f"{item.name} is now approved.",
                    category="verification",
                )
            )
        elif owner and owner.role == UserRole.NGO:
            owner.role = UserRole.CITIZEN
    elif entity_type == "hospital":
        item = db.get(Hospital, entity_id)
        if item is None:
            raise HTTPException(404, "Hospital application not found")
        previous_status = item.verification_status
        item.verification_status = payload.status
        owner = db.get(User, item.owner_user_id) if item.owner_user_id else None
        if owner and payload.status == "approved":
            owner.role = UserRole.HOSPITAL
            db.add(
                Notification(
                    recipient_id=owner.id,
                    title="Hospital verification approved",
                    body=f"{item.name} is now approved.",
                    category="verification",
                )
            )
        elif owner and owner.role == UserRole.HOSPITAL:
            owner.role = UserRole.CITIZEN
    else:
        raise HTTPException(422, "Invalid verification type")

    audit_admin_action(
        db,
        actor_uid=identity[0],
        action="verification.reviewed",
        resource_type=entity_type,
        resource_id=entity_id,
        details={
            "before": previous_status,
            "after": payload.status,
            "reason": payload.reason,
        },
    )
    db.commit()
    return {"id": entity_id, "type": entity_type, "status": payload.status}


@app.get(f"{settings.api_prefix}/admin/activity")
def admin_activity(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_administrator),
):
    activities = db.scalars(
        select(AuditLog).order_by(desc(AuditLog.created_at)).limit(10)
    ).all()
    pending = admin_list_verifications(
        entity_type="all",
        status="pending",
        limit=5,
        offset=0,
        db=db,
        _=identity,
    )["items"]
    unresolved = db.scalars(
        select(Rescue)
        .where(
            Rescue.status.not_in(
                [
                    RescueStatus.COMPLETED,
                    RescueStatus.CANCELLED,
                    RescueStatus.REJECTED,
                ]
            )
        )
        .order_by(desc(Rescue.created_at))
        .limit(10)
    ).all()
    return {
        "recent_activities": [
            {
                "id": item.id,
                "actor_id": item.actor_id,
                "action": item.action,
                "resource_type": item.resource_type,
                "resource_id": item.resource_id,
                "details": item.details,
                "created_at": item.created_at,
            }
            for item in activities
        ],
        "pending_approvals": pending,
        "unresolved_rescues": [
            {
                "id": rescue.id,
                "public_id": rescue.public_id,
                "animal": rescue.animal,
                "location_text": rescue.location_text,
                "status": rescue.status.value,
                "created_at": rescue.created_at,
            }
            for rescue in unresolved
        ],
    }


@app.get(f"{settings.api_prefix}/admin/rescues")
def admin_list_rescues(
    q: str | None = None,
    status: RescueStatus | None = None,
    limit: int = Query(default=25, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    statement = select(Rescue)
    if q and q.strip():
        pattern = f"%{q.strip()}%"
        statement = statement.where(
            or_(
                Rescue.public_id.ilike(pattern),
                Rescue.animal.ilike(pattern),
                Rescue.emergency.ilike(pattern),
                Rescue.location_text.ilike(pattern),
            )
        )
    if status is not None:
        statement = statement.where(Rescue.status == status)
    total = db.scalar(select(func.count()).select_from(statement.subquery())) or 0
    rescues = db.scalars(
        statement.order_by(desc(Rescue.created_at)).limit(limit).offset(offset)
    ).all()
    assignment_by_rescue = {}
    if rescues:
        assignments = db.scalars(
            select(RescueAssignment).where(
                RescueAssignment.rescue_id.in_([item.id for item in rescues])
            )
        ).all()
        assignment_by_rescue = {item.rescue_id: item for item in assignments}
    responder_rows = db.execute(
        select(Volunteer, User)
        .join(User, User.id == Volunteer.user_id)
        .where(
            Volunteer.available.is_(True),
            Volunteer.verification_status == "approved",
            User.active.is_(True),
            User.role == UserRole.VOLUNTEER,
        )
        .order_by(User.display_name, User.email)
    ).all()
    organizations = db.scalars(
        select(Organization)
        .where(
            Organization.active.is_(True),
            Organization.verification_status == "approved",
        )
        .order_by(Organization.name)
    ).all()
    items = []
    for rescue in rescues:
        assignment = assignment_by_rescue.get(rescue.id)
        organization = (
            db.get(Organization, assignment.organization_id) if assignment else None
        )
        reporter = db.get(User, rescue.reporter_id) if rescue.reporter_id else None
        volunteer_user = None
        if assignment and assignment.volunteer_id:
            volunteer = db.get(Volunteer, assignment.volunteer_id)
            volunteer_user = db.get(User, volunteer.user_id) if volunteer else None
        items.append(
            {
                **rescue_out(rescue).model_dump(),
                "reporter": (
                    {
                        "id": reporter.id,
                        "name": reporter.display_name or reporter.email,
                        "email": reporter.email,
                    }
                    if reporter
                    else None
                ),
                "reporter_status": (
                    "Identity linked"
                    if reporter
                    else "Anonymous or legacy record"
                ),
                "assigned_organization": (
                    {
                        "id": organization.id,
                        "name": organization.name,
                    }
                    if organization
                    else None
                ),
                "assigned_responder": (
                    {
                        "id": assignment.volunteer_id,
                        "name": volunteer_user.display_name or volunteer_user.email,
                        "email": volunteer_user.email,
                    }
                    if assignment and volunteer_user
                    else None
                ),
                "allowed_next_statuses": sorted(
                    item.value
                    for item in RESCUE_ALLOWED_TRANSITIONS.get(rescue.status, set())
                ),
            }
        )
    return {
        "items": items,
        "total": total,
        "limit": limit,
        "offset": offset,
        "eligible_responders": [
            {
                "id": volunteer.id,
                "name": user.display_name or user.email,
                "email": user.email,
            }
            for volunteer, user in responder_rows
        ],
        "eligible_organizations": [
            {"id": organization.id, "name": organization.name}
            for organization in organizations
        ],
    }


@app.patch(f"{settings.api_prefix}/admin/rescues/{{rescue_id}}/assignment")
def admin_update_rescue_assignment(
    rescue_id: str,
    payload: AdminRescueAssignmentUpdate,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_administrator),
):
    rescue = db.get(Rescue, rescue_id) or db.scalar(
        select(Rescue).where(Rescue.public_id == rescue_id)
    )
    if rescue is None:
        raise HTTPException(404, "Rescue not found")
    organization = db.get(Organization, payload.organization_id)
    if (
        organization is None
        or not organization.active
        or organization.verification_status != "approved"
    ):
        raise HTTPException(409, "Select an active, verified organization")
    if rescue.status not in {
        RescueStatus.ACCEPTED,
        RescueStatus.VOLUNTEER_ASSIGNED,
    }:
        raise HTTPException(
            409,
            "Move the rescue to Accepted before assigning an organization or responder",
        )

    volunteer = None
    volunteer_user = None
    if payload.volunteer_id:
        volunteer = db.get(Volunteer, payload.volunteer_id)
        volunteer_user = (
            db.get(User, volunteer.user_id) if volunteer is not None else None
        )
        if (
            volunteer is None
            or volunteer_user is None
            or not volunteer.available
            or volunteer.verification_status != "approved"
            or not volunteer_user.active
            or volunteer_user.role != UserRole.VOLUNTEER
        ):
            raise HTTPException(409, "Select an active, verified, available responder")

    assignment = db.scalar(
        select(RescueAssignment).where(RescueAssignment.rescue_id == rescue.id)
    )
    changed = assignment is None or (
        assignment.organization_id != organization.id
        or assignment.volunteer_id != (volunteer.id if volunteer else None)
    )
    if not changed:
        return {
            "rescue_id": rescue.id,
            "organization_id": organization.id,
            "volunteer_id": assignment.volunteer_id,
        }
    if assignment is not None and not (
        payload.reason and payload.reason.strip()
    ):
        raise HTTPException(422, "A reason is required to reassign this rescue")

    previous_assignment = (
        {
            "organization_id": assignment.organization_id,
            "volunteer_id": assignment.volunteer_id,
        }
        if assignment
        else None
    )
    if assignment is None:
        assignment = RescueAssignment(
            rescue_id=rescue.id,
            organization_id=organization.id,
            accepted_at=datetime.now(timezone.utc),
        )
        db.add(assignment)
    assignment.organization_id = organization.id
    assignment.volunteer_id = volunteer.id if volunteer else None
    if volunteer is not None:
        rescue.status = RescueStatus.VOLUNTEER_ASSIGNED
        db.add(
            RescueStatusHistory(
                rescue_id=rescue.id,
                status=RescueStatus.VOLUNTEER_ASSIGNED,
                note=payload.reason,
                changed_by=identity[0],
            )
        )
        db.add(
            Notification(
                recipient_id=volunteer.user_id,
                title="Rescue assignment",
                body=f"You have been assigned rescue {rescue.public_id}.",
                category="rescue",
            )
        )
    audit_admin_action(
        db,
        actor_uid=identity[0],
        action="rescue.assignment_updated",
        resource_type="rescue",
        resource_id=rescue.id,
        details={
            "before": previous_assignment,
            "after": {
                "organization_id": organization.id,
                "volunteer_id": assignment.volunteer_id,
            },
            "reason": payload.reason,
        },
    )
    db.commit()
    return {
        "rescue_id": rescue.id,
        "organization_id": organization.id,
        "volunteer_id": assignment.volunteer_id,
    }


@app.post(f"{settings.api_prefix}/admin/rescues/{{rescue_id}}/escalate")
def admin_escalate_rescue(
    rescue_id: str,
    payload: AdminRescueEscalation,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_administrator),
):
    rescue = db.get(Rescue, rescue_id) or db.scalar(
        select(Rescue).where(Rescue.public_id == rescue_id)
    )
    if rescue is None:
        raise HTTPException(404, "Rescue not found")
    audit_admin_action(
        db,
        actor_uid=identity[0],
        action="rescue.escalated",
        resource_type="rescue",
        resource_id=rescue.id,
        details={"reason": payload.reason.strip(), "status": rescue.status.value},
    )
    db.commit()
    return {"rescue_id": rescue.id, "escalated": True}


@app.post(f"{settings.api_prefix}/organizations", status_code=201)
def create_organization(
    name: str,
    organization_type: str,
    latitude: float | None = None,
    longitude: float | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if identity[1] not in {
        UserRole.CITIZEN,
        UserRole.NGO,
        UserRole.ADMINISTRATOR,
    }:
        raise HTTPException(403, "Citizen, NGO or administrator role required")
    owner = authenticated_user(identity, db)
    owner_user_id = owner.id
    existing = db.scalar(select(Organization).where(Organization.name == name))
    if existing:
        raise HTTPException(409, "Organization already exists")
    item = Organization(
        name=name,
        organization_type=organization_type,
        owner_user_id=owner_user_id,
        latitude=latitude,
        longitude=longitude,
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "name": item.name, "organization_type": item.organization_type,
            "verification_status": item.verification_status, "active": item.active}


@app.get(f"{settings.api_prefix}/organizations/mine")
def get_mine_organization(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if identity[1] not in {UserRole.NGO, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "NGO role required")
    user = authenticated_user(identity, db)
    item = db.scalar(select(Organization).where(Organization.owner_user_id == user.id))
    if item is None:
        raise HTTPException(404, "Organization profile not found")
    return {
        "id": item.id,
        "name": item.name,
        "organization_type": item.organization_type,
        "verification_status": item.verification_status,
        "active": item.active,
    }


@app.patch(f"{settings.api_prefix}/organizations/{{organization_id}}/verification")
def verify_organization(
    organization_id: str,
    verification_status: str,
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    item = db.get(Organization, organization_id)
    if not item:
        raise HTTPException(404, "Organization not found")
    if verification_status not in {"pending", "approved", "rejected"}:
        raise HTTPException(422, "Invalid verification status")
    item.verification_status = verification_status
    db.commit()
    return {"id": item.id, "verification_status": item.verification_status}


@app.post(f"{settings.api_prefix}/volunteers", status_code=201)
def register_volunteer(
    organization_id: str | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    if identity[1] not in {UserRole.CITIZEN, UserRole.VOLUNTEER}:
        raise HTTPException(403, "Citizen or volunteer role required")
    user_id = user.id
    existing = db.scalar(select(Volunteer).where(Volunteer.user_id == user_id))
    if existing:
        return {
            "id": existing.id,
            "user_id": existing.user_id,
            "available": existing.available,
            "verification_status": existing.verification_status,
        }
    item = Volunteer(user_id=user_id, organization_id=organization_id)
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "user_id": item.user_id, "available": item.available,
            "verification_status": item.verification_status}


@app.get(f"{settings.api_prefix}/volunteers/available")
def available_volunteers(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if identity[1] not in {UserRole.NGO, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "NGO or administrator role required")
    rows = db.execute(
        select(Volunteer, User)
        .join(User, User.id == Volunteer.user_id)
        .where(
            Volunteer.available.is_(True),
            Volunteer.verification_status == "approved",
            User.active.is_(True),
        )
        .order_by(User.display_name)
    ).all()
    return [
        {
            "id": volunteer.id,
            "user_id": volunteer.user_id,
            "display_name": user.display_name or user.email,
            "available": volunteer.available,
            "verification_status": volunteer.verification_status,
        }
        for volunteer, user in rows
    ]


@app.patch(f"{settings.api_prefix}/volunteers/{{volunteer_id}}/availability")
def set_volunteer_availability(
    volunteer_id: str,
    available: bool,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    item = db.get(Volunteer, volunteer_id)
    if not item:
        raise HTTPException(404, "Volunteer not found")
    if item.user_id != user.id and identity[1] != UserRole.ADMINISTRATOR:
        raise HTTPException(403, "Volunteer profile belongs to another user")
    if identity[1] not in {UserRole.VOLUNTEER, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Volunteer or administrator role required")
    item.available = available
    db.commit()
    return {"id": item.id, "available": item.available}


@app.post(f"{settings.api_prefix}/veterinarians", status_code=201)
def register_veterinarian(
    hospital_id: str | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    if identity[1] not in {UserRole.CITIZEN, UserRole.VETERINARIAN}:
        raise HTTPException(403, "Citizen or veterinarian role required")
    existing = db.scalar(
        select(Veterinarian).where(Veterinarian.user_id == user.id)
    )
    if existing:
        return {
            "id": existing.id,
            "user_id": existing.user_id,
            "hospital_id": existing.hospital_id,
            "verification_status": existing.verification_status,
        }
    item = Veterinarian(user_id=user.id, hospital_id=hospital_id)
    db.add(item)
    db.commit()
    db.refresh(item)
    return {
        "id": item.id,
        "user_id": item.user_id,
        "hospital_id": item.hospital_id,
        "verification_status": item.verification_status,
    }


@app.get(f"{settings.api_prefix}/veterinarians/mine")
def get_mine_veterinarian(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if identity[1] not in {UserRole.VETERINARIAN, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Veterinarian role required")
    user = authenticated_user(identity, db)
    item = db.scalar(select(Veterinarian).where(Veterinarian.user_id == user.id))
    if item is None:
        raise HTTPException(404, "Veterinarian profile not found")
    return {
        "id": item.id,
        "hospital_id": item.hospital_id,
        "verification_status": item.verification_status,
    }


@app.post(f"{settings.api_prefix}/animals", status_code=201)
def register_animal(
    animal_type: str,
    name: str | None = None,
    rescue_id: str | None = None,
    db: Session = Depends(get_db),
    _: tuple[str, UserRole] = Depends(require_administrator),
):
    item = AnimalRecord(animal_type=animal_type, name=name, rescue_id=rescue_id)
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "animal_type": item.animal_type, "name": item.name,
            "status": item.status, "rescue_id": item.rescue_id}


@app.post(f"{settings.api_prefix}/hospitals", status_code=201)
def register_hospital(
    name: str,
    latitude: float | None = None,
    longitude: float | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if identity[1] not in {
        UserRole.CITIZEN,
        UserRole.HOSPITAL,
        UserRole.ADMINISTRATOR,
    }:
        raise HTTPException(403, "Citizen, hospital or administrator role required")
    owner = authenticated_user(identity, db)
    item = Hospital(
        name=name,
        owner_user_id=owner.id,
        latitude=latitude,
        longitude=longitude,
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "name": item.name, "verification_status": item.verification_status}


@app.get(f"{settings.api_prefix}/hospitals/mine")
def get_mine(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if identity[1] not in {UserRole.HOSPITAL, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Hospital role required")
    user = authenticated_user(identity, db)
    item = db.scalar(select(Hospital).where(Hospital.owner_user_id == user.id))
    if item is None:
        raise HTTPException(404, "Hospital profile not found")
    return {
        "id": item.id,
        "name": item.name,
        "verification_status": item.verification_status,
        "latitude": item.latitude,
        "longitude": item.longitude,
        "active": item.active,
    }


@app.post(f"{settings.api_prefix}/rescues/{{rescue_id}}/clinical-assignment")
def assign_clinical_team(
    rescue_id: str,
    hospital_id: str,
    veterinarian_id: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    if identity[1] not in {UserRole.HOSPITAL, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Hospital or administrator role required")
    rescue = db.get(Rescue, rescue_id) or db.scalar(
        select(Rescue).where(Rescue.public_id == rescue_id)
    )
    if not rescue:
        raise HTTPException(404, "Rescue not found")
    hospital = db.get(Hospital, hospital_id)
    veterinarian = db.get(Veterinarian, veterinarian_id)
    if (
        hospital is None
        or not hospital.active
        or hospital.verification_status != "approved"
    ):
        raise HTTPException(409, "Select an active, approved hospital")
    if (
        veterinarian is None
        or not veterinarian.active
        or veterinarian.verification_status != "approved"
    ):
        raise HTTPException(409, "Select an active, approved veterinarian")
    if identity[1] == UserRole.HOSPITAL:
        user = authenticated_user(identity, db)
        if hospital.owner_user_id != user.id:
            raise HTTPException(403, "Hospital belongs to another user")
    assignment = db.scalar(
        select(RescueAssignment).where(RescueAssignment.rescue_id == rescue.id)
    )
    if assignment is None:
        if identity[1] != UserRole.ADMINISTRATOR:
            raise HTTPException(409, "A rescue organization must accept the rescue first")
        assignment = RescueAssignment(
            rescue_id=rescue.id,
            organization_id="administrator",
            accepted_at=datetime.now(timezone.utc),
        )
        db.add(assignment)
    assignment.hospital_id = hospital.id
    assignment.veterinarian_id = veterinarian.id
    db.add(
        RescueStatusHistory(
            rescue_id=rescue.id,
            status=rescue.status,
            note=f"Clinical team assigned: hospital {hospital.id}, veterinarian {veterinarian.id}",
            changed_by=identity[0],
        )
    )
    db.commit()
    return {
        "rescue_id": rescue.id,
        "hospital_id": hospital.id,
        "veterinarian_id": veterinarian.id,
    }


@app.post(f"{settings.api_prefix}/medical-records", status_code=201)
def create_medical_record(
    animal_id: str,
    diagnosis: str,
    treatment: str,
    hospital_id: str | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    if identity[1] not in {UserRole.VETERINARIAN, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Only an authorized veterinarian may create medical records")
    item = MedicalRecord(
        animal_id=animal_id,
        veterinarian_id=user.id,
        hospital_id=hospital_id,
        diagnosis=diagnosis,
        treatment=treatment,
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "animal_id": item.animal_id, "diagnosis": item.diagnosis,
            "treatment": item.treatment, "recovery_status": item.recovery_status,
            "discharged": item.discharged}


@app.patch(f"{settings.api_prefix}/medical-records/{{record_id}}")
def update_medical_record(
    record_id: str,
    recovery_status: str,
    discharged: bool = False,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    item = db.get(MedicalRecord, record_id)
    if not item:
        raise HTTPException(404, "Medical record not found")
    user = authenticated_user(identity, db)
    if identity[1] not in {UserRole.VETERINARIAN, UserRole.ADMINISTRATOR}:
        raise HTTPException(403, "Veterinarian or administrator role required")
    if item.veterinarian_id != user.id and identity[1] != UserRole.ADMINISTRATOR:
        raise HTTPException(403, "Medical record belongs to another veterinarian")
    if recovery_status not in {"under_treatment", "recovering", "rehabilitated", "discharged"}:
        raise HTTPException(422, "Invalid recovery status")
    item.recovery_status = recovery_status
    item.discharged = discharged
    db.commit()
    return {"id": item.id, "recovery_status": item.recovery_status, "discharged": item.discharged}


@app.post(f"{settings.api_prefix}/appointments", status_code=201)
def create_appointment(
    animal_id: str,
    scheduled_at: datetime,
    reason: str,
    veterinarian_id: str | None = None,
    hospital_id: str | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    animal_id = animal_id.strip()
    reason = reason.strip()
    if not animal_id:
        raise HTTPException(422, "Animal ID is required")
    if not reason:
        raise HTTPException(422, "Reason is required")

    user = authenticated_user(identity, db)
    if identity[1] == UserRole.VETERINARIAN:
        profile = db.scalar(select(Veterinarian).where(Veterinarian.user_id == user.id))
        if profile is None:
            raise HTTPException(404, "Veterinarian profile not found")
        if not profile.active or profile.verification_status != "approved":
            raise HTTPException(403, "Approved active veterinarian profile required")
        assigned_veterinarian_id = profile.id
        assigned_hospital_id = profile.hospital_id or hospital_id
    elif identity[1] == UserRole.HOSPITAL:
        hospital = db.scalar(select(Hospital).where(Hospital.owner_user_id == user.id))
        if hospital is None:
            raise HTTPException(404, "Hospital profile not found")
        if not veterinarian_id:
            raise HTTPException(422, "Veterinarian is required")
        veterinarian = db.get(Veterinarian, veterinarian_id)
        if (
            veterinarian is None
            or not veterinarian.active
            or veterinarian.verification_status != "approved"
        ):
            raise HTTPException(404, "Approved active veterinarian not found")
        assigned_veterinarian_id = veterinarian.id
        assigned_hospital_id = hospital.id
    elif identity[1] == UserRole.ADMINISTRATOR:
        if not veterinarian_id:
            raise HTTPException(422, "Veterinarian is required")
        veterinarian = db.get(Veterinarian, veterinarian_id)
        if (
            veterinarian is None
            or not veterinarian.active
            or veterinarian.verification_status != "approved"
        ):
            raise HTTPException(404, "Approved active veterinarian not found")
        assigned_veterinarian_id = veterinarian.id
        assigned_hospital_id = hospital_id
    else:
        raise HTTPException(403, "Veterinarian or hospital role required")
    item = Appointment(
        animal_id=animal_id,
        veterinarian_id=assigned_veterinarian_id,
        hospital_id=assigned_hospital_id,
        scheduled_at=scheduled_at,
        reason=reason,
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return {
        "id": item.id,
        "animal_id": item.animal_id,
        "veterinarian_id": item.veterinarian_id,
        "hospital_id": item.hospital_id,
        "scheduled_at": item.scheduled_at.isoformat(),
        "reason": item.reason,
        "status": item.status,
    }


@app.get(f"{settings.api_prefix}/appointments")
def list_appointments(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    if identity[1] == UserRole.VETERINARIAN:
        profile = db.scalar(select(Veterinarian).where(Veterinarian.user_id == user.id))
        if profile is None:
            raise HTTPException(404, "Veterinarian profile not found")
        items = db.scalars(select(Appointment).where(Appointment.veterinarian_id == profile.id).order_by(Appointment.scheduled_at)).all()
    elif identity[1] == UserRole.HOSPITAL:
        hospital = db.scalar(select(Hospital).where(Hospital.owner_user_id == user.id))
        if hospital is None:
            raise HTTPException(404, "Hospital profile not found")
        items = db.scalars(select(Appointment).where(Appointment.hospital_id == hospital.id).order_by(Appointment.scheduled_at)).all()
    elif identity[1] == UserRole.ADMINISTRATOR:
        items = db.scalars(select(Appointment).order_by(Appointment.scheduled_at)).all()
    else:
        raise HTTPException(403, "Veterinarian or hospital role required")
    return [{
        "id": item.id,
        "animal_id": item.animal_id,
        "veterinarian_id": item.veterinarian_id,
        "hospital_id": item.hospital_id,
        "scheduled_at": item.scheduled_at.isoformat(),
        "reason": item.reason,
        "status": item.status,
    } for item in items]


@app.patch(f"{settings.api_prefix}/appointments/{{appointment_id}}")
def update_appointment(
    appointment_id: str,
    status: str,
    scheduled_at: datetime | None = None,
    reason: str | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    item = db.get(Appointment, appointment_id)
    if not item:
        raise HTTPException(404, "Appointment not found")

    user = authenticated_user(identity, db)
    veterinarian = db.scalar(
        select(Veterinarian).where(Veterinarian.user_id == user.id)
    ) if identity[1] == UserRole.VETERINARIAN else None
    hospital = db.scalar(
        select(Hospital).where(Hospital.owner_user_id == user.id)
    ) if identity[1] == UserRole.HOSPITAL else None
    if identity[1] == UserRole.VETERINARIAN:
        if veterinarian is None or item.veterinarian_id != veterinarian.id:
            raise HTTPException(403, "Appointment belongs to another veterinarian")
    elif identity[1] == UserRole.HOSPITAL:
        if hospital is None or item.hospital_id != hospital.id:
            raise HTTPException(403, "Appointment belongs to another hospital")
    elif identity[1] != UserRole.ADMINISTRATOR:
        raise HTTPException(403, "Veterinarian, hospital or administrator role required")

    normalized_status = status.strip().lower()
    allowed_statuses = {
        "scheduled",
        "accepted",
        "rejected",
        "rescheduled",
        "cancelled",
        "completed",
    }
    if normalized_status not in allowed_statuses:
        raise HTTPException(422, "Invalid appointment status")
    if normalized_status == "rescheduled" and scheduled_at is None:
        raise HTTPException(422, "A new scheduled time is required")
    if normalized_status in {"rejected", "cancelled"} and reason is not None:
        reason = reason.strip()
        if not reason:
            raise HTTPException(422, "A reason is required")

    if scheduled_at is not None:
        item.scheduled_at = scheduled_at
    if reason is not None:
        item.reason = reason.strip()
    item.status = normalized_status

    recipient_ids = set()
    veterinarian_profile = db.get(Veterinarian, item.veterinarian_id)
    if veterinarian_profile:
        recipient_ids.add(veterinarian_profile.user_id)
    if item.hospital_id:
        hospital_profile = db.get(Hospital, item.hospital_id)
        if hospital_profile and hospital_profile.owner_user_id:
            recipient_ids.add(hospital_profile.owner_user_id)
    for recipient_id in recipient_ids:
        db.add(
            Notification(
                recipient_id=recipient_id,
                title="Appointment updated",
                body=f"Appointment {item.id} is now {normalized_status}.",
                category="appointment",
            )
        )
    db.commit()
    db.refresh(item)
    return {
        "id": item.id,
        "animal_id": item.animal_id,
        "veterinarian_id": item.veterinarian_id,
        "hospital_id": item.hospital_id,
        "scheduled_at": item.scheduled_at.isoformat(),
        "reason": item.reason,
        "status": item.status,
    }


@app.post(f"{settings.api_prefix}/adoptions/{{listing_id}}/applications", status_code=201)
def submit_adoption_application(
    listing_id: str,
    message: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    applicant_id = user.id
    listing = db.get(AdoptionListing, listing_id)
    if not listing or not listing.available:
        raise HTTPException(404, "Adoption listing is unavailable")
    existing = db.scalar(
        select(AdoptionApplication).where(
            AdoptionApplication.listing_id == listing_id,
            AdoptionApplication.applicant_id == applicant_id,
            AdoptionApplication.status.in_(["submitted", "approved"]),
        )
    )
    if existing:
        raise HTTPException(409, "Duplicate adoption application")
    item = AdoptionApplication(listing_id=listing_id, applicant_id=applicant_id, message=message)
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "listing_id": item.listing_id, "status": item.status}


@app.patch(f"{settings.api_prefix}/adoption-applications/{{application_id}}")
def review_adoption_application(
    application_id: str,
    status: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    item = db.get(AdoptionApplication, application_id)
    if not item:
        raise HTTPException(404, "Adoption application not found")
    if identity[1] == UserRole.NGO:
        user = authenticated_user(identity, db)
        listing = db.get(AdoptionListing, item.listing_id)
        organization = db.get(Organization, listing.organization_id) if listing else None
        if organization is None or organization.owner_user_id != user.id:
            raise HTTPException(403, "Adoption listing belongs to another organization")
    elif identity[1] != UserRole.ADMINISTRATOR:
        raise HTTPException(403, "Administrator or NGO role required")
    if status not in {"submitted", "approved", "rejected", "completed"}:
        raise HTTPException(422, "Invalid adoption application status")
    item.status = status
    if status == "completed":
        listing = db.get(AdoptionListing, item.listing_id)
        if listing:
            listing.available = False
    db.commit()
    return {"id": item.id, "status": item.status}


@app.get(f"{settings.api_prefix}/adoption-applications")
def list_adoption_applications(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    statement = select(AdoptionApplication)
    if identity[1] == UserRole.CITIZEN:
        statement = statement.where(AdoptionApplication.applicant_id == user.id)
    elif identity[1] == UserRole.NGO:
        organizations = db.scalars(
            select(Organization).where(Organization.owner_user_id == user.id)
        ).all()
        organization_ids = {item.id for item in organizations}
        listing_ids = [
            item.id
            for item in db.scalars(
                select(AdoptionListing).where(
                    AdoptionListing.organization_id.in_(organization_ids)
                )
            ).all()
        ] if organization_ids else []
        if not listing_ids:
            return []
        statement = statement.where(
            AdoptionApplication.listing_id.in_(listing_ids)
        )
    elif identity[1] != UserRole.ADMINISTRATOR:
        raise HTTPException(403, "Role is not authorized to view adoption applications")
    items = db.scalars(statement.order_by(desc(AdoptionApplication.created_at))).all()
    return [{"id": item.id, "listing_id": item.listing_id,
             "applicant_id": item.applicant_id, "message": item.message,
             "status": item.status, "created_at": item.created_at}
            for item in items]


@app.get(f"{settings.api_prefix}/medical-records")
def list_medical_records(
    animal_id: str | None = None,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    if identity[1] not in {
        UserRole.VETERINARIAN,
        UserRole.HOSPITAL,
        UserRole.ADMINISTRATOR,
    }:
        raise HTTPException(403, "Veterinary role required")
    statement = select(MedicalRecord)
    if animal_id:
        statement = statement.where(MedicalRecord.animal_id == animal_id)
    if identity[1] == UserRole.VETERINARIAN:
        statement = statement.where(MedicalRecord.veterinarian_id == user.id)
    items = db.scalars(statement.order_by(desc(MedicalRecord.created_at))).all()
    return [{"id": item.id, "animal_id": item.animal_id,
             "veterinarian_id": item.veterinarian_id, "diagnosis": item.diagnosis,
             "treatment": item.treatment, "recovery_status": item.recovery_status,
             "discharged": item.discharged, "created_at": item.created_at}
            for item in items]


@app.post(f"{settings.api_prefix}/saved-locations", status_code=201)
def create_saved_location(
    label: str,
    latitude: float,
    longitude: float,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    if not -90 <= latitude <= 90 or not -180 <= longitude <= 180:
        raise HTTPException(422, "Invalid latitude or longitude")
    item = SavedLocation(user_id=user.id, label=label, latitude=latitude, longitude=longitude)
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "label": item.label, "latitude": item.latitude,
            "longitude": item.longitude}


@app.get(f"{settings.api_prefix}/saved-locations")
def list_saved_locations(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    items = db.scalars(
        select(SavedLocation).where(SavedLocation.user_id == user.id)
    ).all()
    return [{"id": item.id, "label": item.label, "latitude": item.latitude,
             "longitude": item.longitude} for item in items]


@app.delete(f"{settings.api_prefix}/saved-locations/{{location_id}}")
def delete_saved_location(
    location_id: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    item = db.get(SavedLocation, location_id)
    if not item:
        raise HTTPException(404, "Saved location not found")
    if item.user_id != user.id:
        raise HTTPException(403, "Saved location belongs to another user")
    db.delete(item)
    db.commit()
    return {"deleted": True}


@app.get(f"{settings.api_prefix}/organizations/nearby")
def nearby_organizations(
    latitude: float,
    longitude: float,
    radius_km: float = 25,
    db: Session = Depends(get_db),
):
    if not -90 <= latitude <= 90 or not -180 <= longitude <= 180:
        raise HTTPException(422, "Invalid latitude or longitude")
    if radius_km <= 0 or radius_km > 500:
        raise HTTPException(422, "Radius must be between 0 and 500 km")

    results = []
    for item in db.scalars(
        select(Organization).where(
            Organization.active.is_(True),
            Organization.verification_status == "approved",
            Organization.latitude.is_not(None),
            Organization.longitude.is_not(None),
        )
    ).all():
        lat_delta = math.radians(item.latitude - latitude)
        lon_delta = math.radians(item.longitude - longitude)
        hav = (
            math.sin(lat_delta / 2) ** 2
            + math.cos(math.radians(latitude))
            * math.cos(math.radians(item.latitude))
            * math.sin(lon_delta / 2) ** 2
        )
        distance = 6371 * 2 * math.atan2(math.sqrt(hav), math.sqrt(1 - hav))
        if distance <= radius_km:
            results.append({
                "id": item.id,
                "name": item.name,
                "organization_type": item.organization_type,
                "latitude": item.latitude,
                "longitude": item.longitude,
                "distance_km": round(distance, 2),
            })
    return sorted(results, key=lambda row: row["distance_km"])


@app.get(f"{settings.api_prefix}/geocoding/search")
async def search_locations(q: str = Query(min_length=3, max_length=200)):
    if not settings.geocoding_provider_url:
        raise HTTPException(503, "Address search provider is not configured")

    provider_url = settings.geocoding_provider_url.rstrip("/")
    search_url = (
        provider_url
        if provider_url.endswith("/search")
        else f"{provider_url}/search"
    )
    try:
        async with httpx.AsyncClient(timeout=10) as client:
            response = await client.get(
                search_url,
                params={"format": "jsonv2", "q": q, "limit": 5},
                headers={"User-Agent": "PawSOS/1.0 (animal rescue location search)"},
            )
            response.raise_for_status()
            provider_results = response.json()
    except httpx.TimeoutException as error:
        raise HTTPException(504, "Address search provider timed out") from error
    except httpx.HTTPError as error:
        raise HTTPException(502, "Address search provider request failed") from error
    except ValueError as error:
        raise HTTPException(502, "Address search provider returned invalid data") from error

    if not isinstance(provider_results, list):
        raise HTTPException(502, "Address search provider returned invalid data")

    results = []
    for place in provider_results:
        if not isinstance(place, dict):
            continue
        try:
            latitude = float(place["lat"])
            longitude = float(place["lon"])
        except (KeyError, TypeError, ValueError):
            continue
        if not -90 <= latitude <= 90 or not -180 <= longitude <= 180:
            continue
        results.append({
            "latitude": latitude,
            "longitude": longitude,
            "display_name": str(place.get("display_name") or ""),
        })
    return results


@app.get(f"{settings.api_prefix}/geocoding/reverse")
async def reverse_geocode(
    latitude: float = Query(ge=-90, le=90),
    longitude: float = Query(ge=-180, le=180),
):
    if not settings.geocoding_provider_url:
        raise HTTPException(503, "Address lookup provider is not configured")

    provider_url = settings.geocoding_provider_url.rstrip("/")
    reverse_url = (
        f"{provider_url[:-len('/search')]}/reverse"
        if provider_url.endswith("/search")
        else f"{provider_url}/reverse"
    )
    try:
        async with httpx.AsyncClient(timeout=10) as client:
            response = await client.get(
                reverse_url,
                params={
                    "format": "jsonv2",
                    "lat": latitude,
                    "lon": longitude,
                },
                headers={"User-Agent": "PawSOS/1.0 (animal rescue location lookup)"},
            )
            response.raise_for_status()
            provider_result = response.json()
    except httpx.TimeoutException as error:
        raise HTTPException(504, "Address lookup provider timed out") from error
    except httpx.HTTPError as error:
        raise HTTPException(502, "Address lookup provider request failed") from error
    except ValueError as error:
        raise HTTPException(502, "Address lookup provider returned invalid data") from error

    if not isinstance(provider_result, dict) or not provider_result.get("display_name"):
        raise HTTPException(404, "No readable address was found for this location")
    return {
        "address": str(provider_result["display_name"]),
        "latitude": latitude,
        "longitude": longitude,
    }


@app.get(f"{settings.api_prefix}/routing/route")
async def get_driving_route(
    origin_latitude: float,
    origin_longitude: float,
    destination_latitude: float,
    destination_longitude: float,
):
    coordinates = (
        origin_latitude,
        origin_longitude,
        destination_latitude,
        destination_longitude,
    )
    if any(not math.isfinite(value) for value in coordinates):
        raise HTTPException(422, "Coordinates must be finite numbers")
    if (
        not -90 <= origin_latitude <= 90
        or not -90 <= destination_latitude <= 90
        or not -180 <= origin_longitude <= 180
        or not -180 <= destination_longitude <= 180
    ):
        raise HTTPException(422, "Invalid latitude or longitude")
    if not settings.routing_provider_url:
        raise HTTPException(503, "Routing provider is not configured")

    provider_url = settings.routing_provider_url.rstrip("/")
    route_prefix = "/route/v1/driving"
    if not provider_url.endswith(route_prefix):
        provider_url += route_prefix
    route_url = (
        f"{provider_url}/{origin_longitude},{origin_latitude};"
        f"{destination_longitude},{destination_latitude}"
    )
    try:
        async with httpx.AsyncClient(timeout=10) as client:
            response = await client.get(
                route_url,
                params={"overview": "full", "geometries": "geojson", "steps": "false"},
                headers={"User-Agent": "PawSOS/1.0 (animal rescue routing)"},
            )
            response.raise_for_status()
            provider_result = response.json()
    except httpx.TimeoutException as error:
        raise HTTPException(504, "Routing provider timed out") from error
    except httpx.HTTPError as error:
        raise HTTPException(502, "Routing provider request failed") from error
    except ValueError as error:
        raise HTTPException(502, "Routing provider returned invalid data") from error

    routes = provider_result.get("routes") if isinstance(provider_result, dict) else None
    if not isinstance(routes, list) or not routes:
        raise HTTPException(404, "No driving route was found")
    route = routes[0]
    geometry = route.get("geometry") if isinstance(route, dict) else None
    raw_coordinates = geometry.get("coordinates") if isinstance(geometry, dict) else None
    if not isinstance(raw_coordinates, list):
        raise HTTPException(502, "Routing provider returned invalid route geometry")

    route_coordinates = []
    for point in raw_coordinates:
        if not isinstance(point, list) or len(point) < 2:
            continue
        try:
            longitude, latitude = float(point[0]), float(point[1])
        except (TypeError, ValueError):
            continue
        if -90 <= latitude <= 90 and -180 <= longitude <= 180:
            route_coordinates.append({
                "latitude": latitude,
                "longitude": longitude,
            })
    if len(route_coordinates) < 2:
        raise HTTPException(502, "Routing provider returned invalid route geometry")

    return {
        "coordinates": route_coordinates,
        "distance_meters": route.get("distance"),
        "duration_seconds": route.get("duration"),
    }


@app.post(f"{settings.api_prefix}/conversations", status_code=201)
def create_conversation(
    rescue_id: str,
    participant_ids: list[str],
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    requester_id = user.id
    rescue = db.get(Rescue, rescue_id) or db.scalar(
        select(Rescue).where(Rescue.public_id == rescue_id)
    )
    if not rescue:
        raise HTTPException(404, "Rescue not found")
    if requester_id not in participant_ids:
        raise HTTPException(403, "Requester must be a conversation participant")
    participants = set(participant_ids)
    active_participants = set(
        db.scalars(
            select(User.id).where(
                User.id.in_(participants),
                User.active.is_(True),
            )
        ).all()
    )
    if participants != active_participants:
        raise HTTPException(422, "Conversation participants must be active users")
    participant_json = json.dumps(sorted(participants))
    existing = db.scalar(select(Conversation).where(Conversation.rescue_id == rescue.id))
    if existing:
        existing_participants = set(json.loads(existing.participant_ids))
        if requester_id not in existing_participants:
            raise HTTPException(403, "Requester is not authorized for this conversation")
        item = existing
    else:
        item = Conversation(rescue_id=rescue.id, participant_ids=participant_json)
        db.add(item)
        db.commit()
        db.refresh(item)
    return {"id": item.id, "rescue_id": rescue.id,
            "participant_ids": json.loads(item.participant_ids)}


@app.get(f"{settings.api_prefix}/conversations")
def list_conversations(
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    items = db.scalars(select(Conversation)).all()
    authorized = []
    for item in items:
        participants = json.loads(item.participant_ids)
        if user.id in participants:
            authorized.append({
                "id": item.id,
                "rescue_id": item.rescue_id,
                "participant_ids": participants,
            })
    return authorized


@app.post(f"{settings.api_prefix}/conversations/{{conversation_id}}/messages", status_code=201)
def send_chat_message(
    conversation_id: str,
    body: str,
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    sender_id = user.id
    conversation = db.get(Conversation, conversation_id)
    if not conversation:
        raise HTTPException(404, "Conversation not found")
    if sender_id not in json.loads(conversation.participant_ids):
        raise HTTPException(403, "Sender is not a conversation participant")
    if not body.strip():
        raise HTTPException(422, "Message body cannot be empty")
    item = ChatMessage(
        conversation_id=conversation_id,
        sender_id=sender_id,
        body=body.strip(),
        read_by=json.dumps([sender_id]),
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "conversation_id": item.conversation_id,
            "sender_id": item.sender_id, "body": item.body,
            "created_at": item.created_at}


@app.get(f"{settings.api_prefix}/conversations/{{conversation_id}}/messages")
def list_chat_messages(
    conversation_id: str,
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    requester_id = user.id
    conversation = db.get(Conversation, conversation_id)
    if not conversation:
        raise HTTPException(404, "Conversation not found")
    if requester_id not in json.loads(conversation.participant_ids):
        raise HTTPException(403, "Requester is not a conversation participant")
    items = db.scalars(
        select(ChatMessage)
        .where(ChatMessage.conversation_id == conversation_id)
        .order_by(desc(ChatMessage.created_at))
        .limit(limit)
        .offset(offset)
    ).all()
    return [{"id": item.id, "sender_id": item.sender_id, "body": item.body,
             "is_mine": item.sender_id == user.id,
             "created_at": item.created_at} for item in reversed(items)]


@app.post(f"{settings.api_prefix}/media/upload")
async def upload_media(
    file: UploadFile = File(...),
    resource_type: str = Query(...),
    resource_id: str = Query(...),
    db: Session = Depends(get_db),
    identity: tuple[str, UserRole] = Depends(require_role),
):
    user = authenticated_user(identity, db)
    allowed = {"image/jpeg", "image/png", "image/webp", "video/mp4", "application/pdf"}
    if file.content_type not in allowed:
        raise HTTPException(415, "Unsupported media type")
    content = await file.read()
    if len(content) > 25 * 1024 * 1024:
        raise HTTPException(413, "Media exceeds 25 MB limit")
    if not settings.cloudinary_cloud_name or not settings.cloudinary_api_key or not settings.cloudinary_api_secret:
        raise HTTPException(503, "Cloudinary is not configured")
    try:
        import cloudinary
        import cloudinary.uploader
        cloudinary.config(
            cloud_name=settings.cloudinary_cloud_name,
            api_key=settings.cloudinary_api_key,
            api_secret=settings.cloudinary_api_secret,
            secure=True,
        )
        upload = cloudinary.uploader.upload(
            content,
            folder=f"pawsos/{resource_type}",
            resource_type="auto",
        )
    except Exception as error:
        raise HTTPException(502, "Cloudinary upload failed") from error
    item = MediaAttachment(
        owner_id=user.id,
        resource_type=resource_type,
        resource_id=resource_id,
        original_name=file.filename or "upload",
        mime_type=file.content_type or "application/octet-stream",
        provider_public_id=upload.get("public_id"),
        secure_url=upload.get("secure_url"),
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return {"id": item.id, "secure_url": item.secure_url,
            "mime_type": item.mime_type, "owner_id": item.owner_id}


chat_connections: dict[str, set[WebSocket]] = defaultdict(set)
rescue_connections: dict[str, set[WebSocket]] = defaultdict(set)


def verify_websocket_identity(websocket: WebSocket) -> str:
    decoded = verify_firebase_id_token(websocket.headers.get("authorization"))
    uid = str(decoded["uid"])
    db = SessionLocal()
    try:
        user = db.scalar(select(User).where(User.firebase_uid == uid))
        if user is None or not user.active:
            raise HTTPException(403, "Active Firebase profile required")
        return user.id
    finally:
        db.close()


@app.websocket("/ws/conversations/{conversation_id}")
async def websocket_chat(websocket: WebSocket, conversation_id: str):
    try:
        user_id = verify_websocket_identity(websocket)
    except HTTPException:
        await websocket.close(code=1008)
        return
    await websocket.accept()
    try:
        db = SessionLocal()
        try:
            conversation = db.get(Conversation, conversation_id)
            if not conversation or user_id not in json.loads(conversation.participant_ids):
                await websocket.close(code=1008)
                return
        finally:
            db.close()
        chat_connections[conversation_id].add(websocket)
        await websocket.send_json({
            "type": "connected",
            "conversation_id": conversation_id,
        })
        while True:
            payload = await websocket.receive_json()
            body = payload.get("body")
            if not isinstance(body, str) or not body.strip():
                await websocket.send_json({"type": "error", "message": "Message body required"})
                continue
            db = SessionLocal()
            try:
                item = ChatMessage(
                    conversation_id=conversation_id,
                    sender_id=user_id,
                    body=body.strip(),
                    read_by=json.dumps([user_id]),
                )
                db.add(item)
                db.commit()
                db.refresh(item)
                event = {
                    "type": "message",
                    "id": item.id,
                    "sender_id": item.sender_id,
                    "body": item.body,
                    "created_at": item.created_at.isoformat(),
                }
            finally:
                db.close()
            for connection in list(chat_connections[conversation_id]):
                await connection.send_json(event)
    except WebSocketDisconnect:
        pass
    finally:
        chat_connections[conversation_id].discard(websocket)


@app.websocket("/ws/rescues/{rescue_id}")
async def websocket_rescue(websocket: WebSocket, rescue_id: str):
    try:
        verify_websocket_identity(websocket)
    except HTTPException:
        await websocket.close(code=1008)
        return
    await websocket.accept()
    try:
        rescue_connections[rescue_id].add(websocket)
        await websocket.send_json({
            "type": "connected",
            "rescue_id": rescue_id,
        })
        while True:
            await websocket.receive_json()
    except WebSocketDisconnect:
        pass
    finally:
        rescue_connections[rescue_id].discard(websocket)

