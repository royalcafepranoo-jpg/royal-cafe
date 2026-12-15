"""Shared Pydantic response schemas."""

from pydantic import BaseModel


class HealthResponse(BaseModel):
    status: str
    database: str
    postgis_version: str | None = None
    environment: str


class MessageResponse(BaseModel):
    message: str
