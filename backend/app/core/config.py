from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_env: str = "development"
    api_prefix: str = "/api/v1"
    database_url: str = "sqlite:///./pawsos.db"
    redis_url: str = ""
    allowed_origins: str = (
        "http://localhost:3000,http://127.0.0.1:3000,http://localhost:8080"
    )
    firebase_project_id: str = ""
    firebase_service_account_json: str = ""
    cloudinary_cloud_name: str = ""
    cloudinary_api_key: str = ""
    cloudinary_api_secret: str = ""
    razorpay_key_id: str = ""
    razorpay_key_secret: str = ""
    razorpay_webhook_secret: str = ""
    resend_api_key: str = ""
    smtp_from: str = ""
    map_provider_url: str = ""
    geocoding_provider_url: str = ""
    routing_provider_url: str = ""
    ai_model_path: str = ""

    def validate_production(self) -> None:
        if self.app_env.lower() != "production":
            return
        missing = []
        if not self.database_url or self.database_url.startswith("sqlite"):
            missing.append("DATABASE_URL")
        if not self.firebase_project_id:
            missing.append("FIREBASE_PROJECT_ID")
        if not self.firebase_service_account_json:
            missing.append("FIREBASE_SERVICE_ACCOUNT_JSON")
        if "*" in self.cors_origins:
            missing.append("ALLOWED_ORIGINS (wildcard forbidden)")
        if missing:
            raise RuntimeError(
                "Production configuration missing: " + ", ".join(missing)
            )

    @property
    def cors_origins(self) -> list[str]:
        return [origin.strip() for origin in self.allowed_origins.split(",") if origin.strip()]


@lru_cache
def get_settings() -> Settings:
    return Settings()

