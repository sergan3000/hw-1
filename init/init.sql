-- выполняется один раз при первом старте контейнера (пока volume пустой)

CREATE SCHEMA IF NOT EXISTS raw;

CREATE TABLE IF NOT EXISTS raw.characters (
    character_id    INTEGER PRIMARY KEY,
    name            TEXT NOT NULL,
    status          TEXT,
    species         TEXT,
    subtype         TEXT,
    gender          TEXT,
    origin_name     TEXT,
    location_name   TEXT,
    episodes_count  INTEGER,
    first_episode   INTEGER,
    image_url       TEXT,
    created_at      TIMESTAMPTZ,
    loaded_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE raw.characters IS 'Персонажи из Rick and Morty API (/character)';
