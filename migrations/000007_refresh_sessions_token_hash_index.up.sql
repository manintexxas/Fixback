-- Active: 1796614802250@@127.0.0.1@5432@fixback_app
CREATE UNIQUE INDEX refresh_sessions_token_hash_uq ON public.refresh_sessions (token_hash);