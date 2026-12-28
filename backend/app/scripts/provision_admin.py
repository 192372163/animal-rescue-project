import argparse
import json
import sys

import firebase_admin
from firebase_admin import auth, credentials
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.database import Base, SessionLocal, engine
from app.models.platform import AuditLog, User, UserRole
import app.models.platform  # noqa: F401
import app.models.rescue  # noqa: F401


def provision_backend_admin(
    db: Session,
    *,
    firebase_uid: str,
    email: str,
    display_name: str | None,
    operator: str,
) -> User:
    email = email.strip().lower()
    user_by_uid = db.scalar(select(User).where(User.firebase_uid == firebase_uid))
    user_by_email = db.scalar(
        select(User).where(func.lower(User.email) == email)
    )
    if user_by_uid and user_by_email and user_by_uid.id != user_by_email.id:
        raise ValueError("Firebase UID and email already belong to different profiles.")

    user = user_by_uid or user_by_email
    if user is not None and user.firebase_uid not in {None, firebase_uid}:
        raise ValueError("Email is already linked to a different Firebase UID.")
    if user is not None and not user.active:
        raise ValueError("Cannot provision an inactive account.")
    if user is None:
        user = User(firebase_uid=firebase_uid, email=email)

    user.firebase_uid = firebase_uid
    user.email = email
    if display_name:
        user.display_name = display_name
    user.role = UserRole.ADMINISTRATOR
    db.add(user)
    db.flush()
    db.add(
        AuditLog(
            actor_id=f"local-cli:{operator}",
            action="administrator.provisioned",
            resource_type="user",
            resource_id=user.id,
            details=json.dumps(
                {"firebase_uid": firebase_uid, "email": email, "role": "administrator"}
            ),
        )
    )
    db.commit()
    db.refresh(user)
    return user


def _firebase_auth():
    settings = get_settings()
    if not settings.firebase_project_id or not settings.firebase_service_account_json:
        raise RuntimeError(
            "Set FIREBASE_PROJECT_ID and FIREBASE_SERVICE_ACCOUNT_JSON in backend/.env."
        )
    try:
        service_account = json.loads(settings.firebase_service_account_json)
    except json.JSONDecodeError as error:
        raise RuntimeError("FIREBASE_SERVICE_ACCOUNT_JSON is invalid JSON.") from error

    try:
        app = firebase_admin.get_app()
    except ValueError:
        app = firebase_admin.initialize_app(
            credentials.Certificate(service_account),
            {"projectId": settings.firebase_project_id},
        )
    return auth, app


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Provision an existing Firebase account as a PawSOS administrator."
    )
    account = parser.add_mutually_exclusive_group(required=True)
    account.add_argument("--uid", help="Existing Firebase user UID.")
    account.add_argument(
        "--email",
        help="Email of an existing Firebase account; it must be verified.",
    )
    parser.add_argument(
        "--operator",
        required=True,
        help="Operator or change-ticket identifier recorded in the audit log.",
    )
    args = parser.parse_args(argv)
    operator = args.operator.strip()
    if not operator or len(operator) > 100:
        parser.error("--operator must contain 1 to 100 characters.")

    try:
        firebase_auth, firebase_app = _firebase_auth()
        firebase_user = (
            firebase_auth.get_user(args.uid, app=firebase_app)
            if args.uid
            else firebase_auth.get_user_by_email(args.email.strip(), app=firebase_app)
        )
        if firebase_user.disabled:
            raise RuntimeError("The Firebase account is disabled.")
        if not firebase_user.email:
            raise RuntimeError("The Firebase account must have an email address.")
        if args.email and not firebase_user.email_verified:
            raise RuntimeError("The Firebase email address has not been verified.")

        Base.metadata.create_all(bind=engine)
        with SessionLocal() as db:
            user = provision_backend_admin(
                db,
                firebase_uid=firebase_user.uid,
                email=firebase_user.email,
                display_name=firebase_user.display_name,
                operator=operator,
            )
        print(
            f"Administrator role provisioned for {user.email} "
            f"(Firebase UID {firebase_user.uid})."
        )
        return 0
    except (RuntimeError, ValueError, firebase_admin.exceptions.FirebaseError) as error:
        print(f"Administrator provisioning failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
