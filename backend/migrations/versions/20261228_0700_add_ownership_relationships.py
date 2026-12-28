"""Add rescue reporter and professional applicant ownership relationships.

Revision ID: 20261228_0700
Revises:
Create Date: 2026-12-28
"""

from alembic import op
import sqlalchemy as sa


revision = "20261228_0700"
down_revision = None
branch_labels = None
depends_on = None


def upgrade():
    bind = op.get_bind()
    inspector = sa.inspect(bind)

    rescue_columns = {column["name"] for column in inspector.get_columns("rescues")}
    organization_columns = {
        column["name"] for column in inspector.get_columns("organizations")
    }
    hospital_columns = {
        column["name"] for column in inspector.get_columns("hospitals")
    }
    user_columns = {column["name"] for column in inspector.get_columns("users")}

    if "profile_photo_url" not in user_columns:
        with op.batch_alter_table("users") as batch_op:
            batch_op.add_column(sa.Column("profile_photo_url", sa.Text(), nullable=True))
    if "notification_preferences" not in user_columns:
        with op.batch_alter_table("users") as batch_op:
            batch_op.add_column(
                sa.Column(
                    "notification_preferences",
                    sa.Text(),
                    nullable=False,
                    server_default='{"push":true,"in_app":true}',
                )
            )

    if "reporter_id" not in rescue_columns:
        with op.batch_alter_table("rescues") as batch_op:
            batch_op.add_column(sa.Column("reporter_id", sa.String(length=36), nullable=True))
            batch_op.create_index("ix_rescues_reporter_id", ["reporter_id"])
            batch_op.create_foreign_key(
                "fk_rescues_reporter_id_users",
                "users",
                ["reporter_id"],
                ["id"],
                ondelete="SET NULL",
            )

    if "owner_user_id" not in organization_columns:
        with op.batch_alter_table("organizations") as batch_op:
            batch_op.add_column(sa.Column("owner_user_id", sa.String(length=36), nullable=True))
            batch_op.create_index("ix_organizations_owner_user_id", ["owner_user_id"])
            batch_op.create_foreign_key(
                "fk_organizations_owner_user_id_users",
                "users",
                ["owner_user_id"],
                ["id"],
                ondelete="SET NULL",
            )

    if "owner_user_id" not in hospital_columns:
        with op.batch_alter_table("hospitals") as batch_op:
            batch_op.add_column(sa.Column("owner_user_id", sa.String(length=36), nullable=True))
            batch_op.create_index("ix_hospitals_owner_user_id", ["owner_user_id"])
            batch_op.create_foreign_key(
                "fk_hospitals_owner_user_id_users",
                "users",
                ["owner_user_id"],
                ["id"],
                ondelete="SET NULL",
            )

    table_names = set(inspector.get_table_names())
    if "support_tickets" not in table_names:
        op.create_table(
            "support_tickets",
            sa.Column("id", sa.String(length=36), nullable=False),
            sa.Column("user_id", sa.String(length=36), nullable=True),
            sa.Column("subject", sa.String(length=200), nullable=False),
            sa.Column("message", sa.Text(), nullable=False),
            sa.Column("category", sa.String(length=50), nullable=False),
            sa.Column("status", sa.String(length=32), nullable=False),
            sa.Column("created_at", sa.DateTime(), nullable=False),
            sa.ForeignKeyConstraint(
                ["user_id"],
                ["users.id"],
                ondelete="SET NULL",
            ),
            sa.PrimaryKeyConstraint("id"),
        )
        op.create_index(
            "ix_support_tickets_user_id",
            "support_tickets",
            ["user_id"],
        )
        op.create_index(
            "ix_support_tickets_status",
            "support_tickets",
            ["status"],
        )
    if "veterinarians" not in table_names:
        op.create_table(
            "veterinarians",
            sa.Column("id", sa.String(length=36), nullable=False),
            sa.Column("user_id", sa.String(length=36), nullable=False),
            sa.Column("hospital_id", sa.String(length=36), nullable=True),
            sa.Column("verification_status", sa.String(length=32), nullable=False),
            sa.Column("active", sa.Boolean(), nullable=False),
            sa.Column("created_at", sa.DateTime(), nullable=False),
            sa.ForeignKeyConstraint(
                ["hospital_id"],
                ["hospitals.id"],
                ondelete="SET NULL",
            ),
            sa.ForeignKeyConstraint(
                ["user_id"],
                ["users.id"],
                ondelete="CASCADE",
            ),
            sa.PrimaryKeyConstraint("id"),
        )
        op.create_index(
            "ix_veterinarians_user_id",
            "veterinarians",
            ["user_id"],
            unique=True,
        )
        op.create_index(
            "ix_veterinarians_hospital_id",
            "veterinarians",
            ["hospital_id"],
        )
        op.create_index(
            "ix_veterinarians_verification_status",
            "veterinarians",
            ["verification_status"],
        )


def downgrade():
    table_names = set(sa.inspect(op.get_bind()).get_table_names())
    if "veterinarians" in table_names:
        op.drop_index(
            "ix_veterinarians_verification_status",
            table_name="veterinarians",
        )
        op.drop_index("ix_veterinarians_hospital_id", table_name="veterinarians")
        op.drop_index("ix_veterinarians_user_id", table_name="veterinarians")
        op.drop_table("veterinarians")

    with op.batch_alter_table("rescues") as batch_op:
        batch_op.drop_index("ix_rescues_reporter_id")
        batch_op.drop_constraint("fk_rescues_reporter_id_users", type="foreignkey")
        batch_op.drop_column("reporter_id")

    with op.batch_alter_table("organizations") as batch_op:
        batch_op.drop_index("ix_organizations_owner_user_id")
        batch_op.drop_constraint(
            "fk_organizations_owner_user_id_users",
            type="foreignkey",
        )
        batch_op.drop_column("owner_user_id")

    with op.batch_alter_table("hospitals") as batch_op:
        batch_op.drop_index("ix_hospitals_owner_user_id")
        batch_op.drop_constraint(
            "fk_hospitals_owner_user_id_users",
            type="foreignkey",
        )
        batch_op.drop_column("owner_user_id")
