"""Vercel entry point: Vercel's Flask preset serves the `app` object defined here."""
from app import create_app

app = create_app()
