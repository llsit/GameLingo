-- GameLingo local schema v1. Run within a migration transaction.
-- Connection pragmas must also be configured on all runtime connections.
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;
PRAGMA busy_timeout = 3000;
PRAGMA secure_delete = ON;

BEGIN IMMEDIATE;
CREATE TABLE schema_migrations (
  version INTEGER PRIMARY KEY,
  checksum TEXT NOT NULL,
  applied_at_ms INTEGER NOT NULL
) STRICT;

CREATE TABLE model_artifacts (
  id TEXT PRIMARY KEY,
  repo_id TEXT NOT NULL,
  revision TEXT NOT NULL,
  filename TEXT NOT NULL,
  artifact_sha256 TEXT NOT NULL UNIQUE CHECK(length(artifact_sha256)=64),
  local_relpath TEXT NOT NULL UNIQUE,
  size_bytes INTEGER NOT NULL CHECK(size_bytes>0),
  quantization TEXT NOT NULL,
  runtime_id TEXT NOT NULL,
  runtime_version TEXT NOT NULL,
  runtime_build_hash TEXT NOT NULL,
  tokenizer_sha256 TEXT NOT NULL CHECK(length(tokenizer_sha256)=64),
  template_sha256 TEXT NOT NULL CHECK(length(template_sha256)=64),
  languages_json TEXT NOT NULL,
  license_id TEXT NOT NULL,
  license_url TEXT NOT NULL,
  license_sha256 TEXT NOT NULL CHECK(length(license_sha256)=64),
  review_status TEXT NOT NULL CHECK(review_status IN ('pending','approved','rejected')),
  verification_status TEXT NOT NULL CHECK(verification_status IN ('imported','verified','ready','invalid')),
  created_at_ms INTEGER NOT NULL,
  verified_at_ms INTEGER
) STRICT;

CREATE TABLE game_profiles (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL CHECK(length(trim(name))>0),
  executable_hint TEXT,
  source_lang TEXT NOT NULL DEFAULT 'en',
  target_lang TEXT NOT NULL DEFAULT 'th',
  model_artifact_id TEXT REFERENCES model_artifacts(id) ON DELETE SET NULL,
  mode TEXT NOT NULL DEFAULT 'eco' CHECK(mode IN ('eco','balanced','quality')),
  ocr_interval_ms INTEGER NOT NULL DEFAULT 500 CHECK(ocr_interval_ms BETWEEN 200 AND 2000),
  inference_threads INTEGER NOT NULL DEFAULT 2 CHECK(inference_threads BETWEEN 1 AND 64),
  decode_config_json TEXT NOT NULL DEFAULT '{}',
  glossary_revision INTEGER NOT NULL DEFAULT 0 CHECK(glossary_revision>=0),
  policy_ack_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  CHECK(source_lang<>target_lang)
) STRICT;

CREATE TABLE capture_regions (
  profile_id TEXT PRIMARY KEY REFERENCES game_profiles(id) ON DELETE CASCADE,
  x REAL NOT NULL CHECK(x>=0 AND x<1),
  y REAL NOT NULL CHECK(y>=0 AND y<1),
  width REAL NOT NULL CHECK(width>0 AND width<=1),
  height REAL NOT NULL CHECK(height>0 AND height<=1),
  reference_width_px INTEGER NOT NULL CHECK(reference_width_px>0),
  reference_height_px INTEGER NOT NULL CHECK(reference_height_px>0),
  CHECK(x+width<=1.00000001), CHECK(y+height<=1.00000001)
) STRICT;

CREATE TABLE overlay_settings (
  profile_id TEXT PRIMARY KEY REFERENCES game_profiles(id) ON DELETE CASCADE,
  anchor TEXT NOT NULL DEFAULT 'bottom_center' CHECK(anchor IN ('bottom_center','top_center','custom')),
  offset_x REAL NOT NULL DEFAULT 0 CHECK(offset_x BETWEEN -1 AND 1),
  offset_y REAL NOT NULL DEFAULT -0.08 CHECK(offset_y BETWEEN -1 AND 1),
  width_ratio REAL NOT NULL DEFAULT 0.7 CHECK(width_ratio BETWEEN 0.1 AND 1),
  font_family TEXT NOT NULL DEFAULT 'Leelawadee UI',
  font_size_dip REAL NOT NULL DEFAULT 26 CHECK(font_size_dip BETWEEN 18 AND 40),
  background_opacity REAL NOT NULL DEFAULT 0.75 CHECK(background_opacity BETWEEN 0.2 AND 0.95),
  text_opacity REAL NOT NULL DEFAULT 1 CHECK(text_opacity BETWEEN 0.5 AND 1),
  show_source INTEGER NOT NULL DEFAULT 0 CHECK(show_source IN (0,1))
) STRICT;

CREATE TABLE glossary_entries (
  id TEXT PRIMARY KEY,
  profile_id TEXT NOT NULL REFERENCES game_profiles(id) ON DELETE CASCADE,
  source_lang TEXT NOT NULL,
  target_lang TEXT NOT NULL,
  source_normalized TEXT NOT NULL CHECK(length(source_normalized)>0),
  target_text TEXT NOT NULL CHECK(length(target_text)>0),
  updated_at_ms INTEGER NOT NULL,
  UNIQUE(profile_id,source_lang,target_lang,source_normalized)
) STRICT;

CREATE TABLE app_settings (
  key TEXT PRIMARY KEY,
  schema_version INTEGER NOT NULL CHECK(schema_version>0),
  value_json TEXT NOT NULL,
  updated_at_ms INTEGER NOT NULL
) STRICT;

CREATE TABLE translation_cache (
  cache_key TEXT PRIMARY KEY CHECK(length(cache_key)=64),
  profile_id TEXT NOT NULL REFERENCES game_profiles(id) ON DELETE CASCADE,
  model_artifact_id TEXT NOT NULL REFERENCES model_artifacts(id) ON DELETE CASCADE,
  engine_fingerprint TEXT NOT NULL CHECK(length(engine_fingerprint)=64),
  source_lang TEXT NOT NULL,
  target_lang TEXT NOT NULL,
  normalized_text TEXT NOT NULL,
  translated_text TEXT NOT NULL CHECK(length(translated_text)>0),
  glossary_revision INTEGER NOT NULL,
  created_at_ms INTEGER NOT NULL,
  last_accessed_at_ms INTEGER NOT NULL,
  expires_at_ms INTEGER NOT NULL,
  hit_count INTEGER NOT NULL DEFAULT 0 CHECK(hit_count>=0),
  payload_bytes INTEGER NOT NULL CHECK(payload_bytes>=0)
) STRICT;
CREATE INDEX cache_expiry_idx ON translation_cache(expires_at_ms);
CREATE INDEX cache_lru_idx ON translation_cache(last_accessed_at_ms);
CREATE INDEX cache_profile_idx ON translation_cache(profile_id);

CREATE TABLE translation_history (
  id TEXT PRIMARY KEY,
  profile_id TEXT NOT NULL REFERENCES game_profiles(id) ON DELETE CASCADE,
  request_id TEXT NOT NULL,
  source_lang TEXT NOT NULL,
  target_lang TEXT NOT NULL,
  source_text TEXT NOT NULL,
  translated_text TEXT NOT NULL,
  engine_fingerprint TEXT NOT NULL,
  result_origin TEXT NOT NULL CHECK(result_origin IN ('engine','cache','glossary')),
  created_at_ms INTEGER NOT NULL
) STRICT;
CREATE INDEX history_retention_idx ON translation_history(created_at_ms);
CREATE INDEX history_profile_idx ON translation_history(profile_id);

CREATE TABLE benchmark_runs (
  id TEXT PRIMARY KEY,
  model_artifact_id TEXT REFERENCES model_artifacts(id) ON DELETE SET NULL,
  engine_fingerprint TEXT NOT NULL,
  app_commit TEXT NOT NULL,
  machine_json TEXT NOT NULL,
  configuration_json TEXT NOT NULL,
  dataset_revision TEXT NOT NULL,
  started_at_ms INTEGER NOT NULL,
  completed_at_ms INTEGER,
  status TEXT NOT NULL CHECK(status IN ('running','completed','failed'))
) STRICT;

CREATE TABLE benchmark_samples (
  run_id TEXT NOT NULL REFERENCES benchmark_runs(id) ON DELETE CASCADE,
  sample_index INTEGER NOT NULL,
  fixture_id TEXT NOT NULL,
  source_lang TEXT NOT NULL,
  target_lang TEXT NOT NULL,
  warm INTEGER NOT NULL CHECK(warm IN (0,1)),
  cache_hit INTEGER NOT NULL CHECK(cache_hit IN (0,1)),
  capture_ms REAL CHECK(capture_ms>=0),
  ocr_ms REAL CHECK(ocr_ms>=0),
  stabilization_ms REAL CHECK(stabilization_ms>=0),
  inference_ms REAL CHECK(inference_ms>=0),
  end_to_end_ms REAL CHECK(end_to_end_ms>=0),
  peak_private_bytes INTEGER CHECK(peak_private_bytes>=0),
  peak_gpu_bytes INTEGER CHECK(peak_gpu_bytes>=0),
  adequacy_score REAL CHECK(adequacy_score BETWEEN 1 AND 5),
  critical_error INTEGER CHECK(critical_error IN (0,1)),
  error_code TEXT,
  PRIMARY KEY(run_id,sample_index)
) STRICT;
-- Migration runner supplies SHA256 of this file and current UTC epoch ms.
-- INSERT INTO schema_migrations(version,checksum,applied_at_ms) VALUES(1,?,?);
PRAGMA user_version = 1;
COMMIT;
