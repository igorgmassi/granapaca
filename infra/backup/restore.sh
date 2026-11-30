#!/usr/bin/env bash
# Encrypted backup restore and verification script for GranaPaCa (RF-65, RNF-24, ADR-029).
# Usage: ./restore.sh [postgres_snapshot_id] [files_snapshot_id]
# - When omitted, restores the latest 'postgres' snapshot (and latest 'files' snapshot if present).
# - When postgres_snapshot_id is explicit and files_snapshot_id is omitted, files restore is skipped
#   unless FILES_SNAPSHOT_ID (or the 2nd argument) is provided (e.g. a matching snapshot ID or 'latest').
# - Set RESTORE_FILES=false to skip restoring the files volume.

set -Eeuo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_DIR="${COMPOSE_DIR:-$(cd "${SCRIPT_DIR}/.." && pwd)}"
COMPOSE_FILE="${COMPOSE_FILE:-${COMPOSE_DIR}/compose.yaml}"
APPDATA_VOLUME="${APPDATA_VOLUME:-granapaca_appdata}"
POSTGRES_IMAGE="postgres:18-alpine@sha256:0115267ab5a509022df9319c77be365cef335adb71556c75f60f5360ee247e71"
SNAPSHOT_ID="${1:-latest}"
FILES_SNAPSHOT_ID="${2:-${FILES_SNAPSHOT_ID:-}}"
RESTORE_FILES="${RESTORE_FILES:-true}"

CURRENT_STEP="init"
RESTORE_SUCCEEDED="false"
API_WAS_RUNNING="false"
API_STOPPED="false"
DB_MODIFIED="false"
FILES_MODIFIED="false"

log() {
  printf '%s [granapaca-restore] %s\n' "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" "$1"
}

on_exit() {
  local exit_code=$?
  if [[ "$RESTORE_SUCCEEDED" != "true" ]]; then
    log "ERROR: restore failed during step '${CURRENT_STEP}' (exit ${exit_code})."
    log "STATE: db_modified=${DB_MODIFIED}, files_modified=${FILES_MODIFIED}, api_was_running=${API_WAS_RUNNING}, api_stopped=${API_STOPPED}."
    if [[ "$API_STOPPED" == "true" ]]; then
      log "ACTION REQUIRED: api container remains stopped. Inspect database/files state before running: docker compose -f \"${COMPOSE_FILE}\" start api"
    fi
  fi
}
trap on_exit EXIT

validate_snapshot_id() {
  local name="$1"
  local value="$2"
  if [[ ! "$value" =~ ^(latest|[0-9a-fA-F]{8,64})$ ]]; then
    log "ERROR: ${name} has invalid format '${value}' (expected 'latest' or 8-64 hex characters)."
    return 1
  fi
}

json_array_has_items() {
  local json="$1"
  if command -v jq >/dev/null 2>&1; then
    local count
    count="$(printf '%s' "$json" | jq 'if type == "array" then length else 0 end')"
    [[ "$count" -gt 0 ]]
  else
    local compact
    compact="$(printf '%s' "$json" | tr -d '[:space:]')"
    [[ -n "$compact" && "$compact" != "[]" && "$compact" != "null" ]]
  fi
}

snapshot_contains_file() {
  local expected_file="$1"
  shift
  local ls_output
  if ! ls_output="$(restic ls "$@" 2>/dev/null)"; then
    return 1
  fi
  printf '%s\n' "$ls_output" | grep -qxF -e "$expected_file" -e "/${expected_file}"
}

read_env_value() {
  local key="$1"
  local default_value="$2"
  local env_file="${COMPOSE_DIR}/.env"
  local value=""

  if [[ -f "$env_file" ]]; then
    value="$(grep -E "^${key}=" "$env_file" | tail -n 1 | cut -d'=' -f2- | tr -d '\r' || true)"
  fi

  if [[ -n "$value" ]]; then
    printf '%s' "$value"
  else
    printf '%s' "$default_value"
  fi
}

require_prerequisites() {
  CURRENT_STEP="prerequisites"

  if [[ -z "${RESTIC_REPOSITORY:-}" ]]; then
    log "ERROR: RESTIC_REPOSITORY must be set."
    return 1
  fi
  if [[ -z "${RESTIC_PASSWORD_FILE:-}" || ! -r "${RESTIC_PASSWORD_FILE}" || ! -s "${RESTIC_PASSWORD_FILE}" ]]; then
    log "ERROR: RESTIC_PASSWORD_FILE must point to a readable non-empty file."
    return 1
  fi
  if ! command -v docker >/dev/null 2>&1; then
    log "ERROR: docker is required."
    return 1
  fi
  if ! command -v restic >/dev/null 2>&1; then
    log "ERROR: restic is required."
    return 1
  fi
  if [[ ! -f "$COMPOSE_FILE" ]]; then
    log "ERROR: compose file not found at ${COMPOSE_FILE}."
    return 1
  fi

  validate_snapshot_id "SNAPSHOT_ID" "$SNAPSHOT_ID"
  if [[ -n "$FILES_SNAPSHOT_ID" ]]; then
    validate_snapshot_id "FILES_SNAPSHOT_ID" "$FILES_SNAPSHOT_ID"
  fi
  if [[ "$RESTORE_FILES" != "true" && "$RESTORE_FILES" != "false" ]]; then
    log "ERROR: RESTORE_FILES must be 'true' or 'false' (got '${RESTORE_FILES}')."
    return 1
  fi
}

restore_files_volume() {
  local files_target="$1"
  shift
  local -a files_dump_args=("$@")
  local staging_dir
  staging_dir=".restore-staging-$$-$(date -u +%s)"
  local -a pipe_statuses
  local dump_status tar_status

  docker volume create "$APPDATA_VOLUME" >/dev/null

  set +e
  restic dump "${files_dump_args[@]}" -- "$files_target" granapaca-files.tar \
    | docker run --rm -i \
      --network=none \
      --cap-drop=ALL \
      --cap-add=CHOWN \
      --cap-add=DAC_OVERRIDE \
      --cap-add=FOWNER \
      --security-opt=no-new-privileges:true \
      --read-only \
      --pids-limit=64 \
      -v "${APPDATA_VOLUME}:/data" \
      "$POSTGRES_IMAGE" \
      sh -ec 'staging="/data/$1"; rm -rf -- "$staging" && mkdir -p -- "$staging" && tar -xf - -C "$staging"' _ "$staging_dir"
  pipe_statuses=("${PIPESTATUS[@]}")
  dump_status=${pipe_statuses[0]}
  tar_status=${pipe_statuses[1]}
  set -e

  if [[ "$dump_status" -ne 0 || "$tar_status" -ne 0 ]]; then
    docker run --rm \
      --network=none \
      --cap-drop=ALL \
      --cap-add=DAC_OVERRIDE \
      --security-opt=no-new-privileges:true \
      --read-only \
      --pids-limit=64 \
      -v "${APPDATA_VOLUME}:/data" \
      "$POSTGRES_IMAGE" \
      sh -ec 'rm -rf -- "/data/$1"' _ "$staging_dir" >/dev/null 2>&1 || true
    log "ERROR: files restore stream failed (restic=${dump_status}, tar=${tar_status}); existing volume contents were preserved."
    return 1
  fi

  FILES_MODIFIED="true"
  docker run --rm \
    --network=none \
    --cap-drop=ALL \
    --cap-add=CHOWN \
    --cap-add=DAC_OVERRIDE \
    --cap-add=FOWNER \
    --security-opt=no-new-privileges:true \
    --read-only \
    --pids-limit=64 \
    -v "${APPDATA_VOLUME}:/data" \
    "$POSTGRES_IMAGE" \
    sh -ec '
      staging_name="$1"
      staging="/data/${staging_name}"
      find /data -mindepth 1 -maxdepth 1 ! -name "$staging_name" -exec rm -rf -- {} +
      find "$staging" -mindepth 1 -maxdepth 1 -exec mv -f -- {} /data/ \;
      rmdir -- "$staging"
      chown -R 1654:1654 /data
    ' _ "$staging_dir"
}

main() {
  require_prerequisites

  local postgres_db postgres_user
  postgres_db="${POSTGRES_DB:-$(read_env_value "POSTGRES_DB" "granapaca")}"
  postgres_user="${POSTGRES_USER:-$(read_env_value "POSTGRES_USER" "granapaca")}"

  CURRENT_STEP="postgres_healthcheck"
  log "Checking PostgreSQL container health..."
  docker compose -f "$COMPOSE_FILE" exec -T db \
    pg_isready -U "$postgres_user" -d "$postgres_db" >/dev/null

  CURRENT_STEP="validate_postgres_snapshot"
  local dump_args=()
  local pg_snapshots_json
  if [[ "$SNAPSHOT_ID" == "latest" ]]; then
    dump_args+=(--tag postgres)
    pg_snapshots_json="$(restic snapshots --tag postgres --latest 1 --json)"
  else
    pg_snapshots_json="$(restic snapshots --json -- "$SNAPSHOT_ID")"
  fi

  if ! json_array_has_items "$pg_snapshots_json"; then
    log "ERROR: PostgreSQL snapshot '${SNAPSHOT_ID}' not found in repository."
    return 1
  fi
  if ! snapshot_contains_file "granapaca-postgres.dump" "${dump_args[@]}" -- "$SNAPSHOT_ID"; then
    log "ERROR: PostgreSQL snapshot '${SNAPSHOT_ID}' does not contain granapaca-postgres.dump."
    return 1
  fi

  CURRENT_STEP="validate_files_snapshot"
  local should_restore_files="false"
  local files_target=""
  local files_dump_args=()
  local files_snapshots_json

  if [[ "$RESTORE_FILES" != "true" ]]; then
    log "RESTORE_FILES=${RESTORE_FILES}; skipping files volume restore."
  elif [[ -n "$FILES_SNAPSHOT_ID" ]]; then
    files_target="$FILES_SNAPSHOT_ID"
    if [[ "$FILES_SNAPSHOT_ID" == "latest" ]]; then
      files_dump_args+=(--tag files)
      files_snapshots_json="$(restic snapshots --tag files --latest 1 --json)"
    else
      files_snapshots_json="$(restic snapshots --json -- "$FILES_SNAPSHOT_ID")"
    fi

    if ! json_array_has_items "$files_snapshots_json"; then
      log "ERROR: requested files snapshot '${FILES_SNAPSHOT_ID}' not found in repository."
      return 1
    fi
    if ! snapshot_contains_file "granapaca-files.tar" "${files_dump_args[@]}" -- "$files_target"; then
      log "ERROR: files snapshot '${FILES_SNAPSHOT_ID}' does not contain granapaca-files.tar."
      return 1
    fi
    should_restore_files="true"
  elif [[ "$SNAPSHOT_ID" == "latest" ]]; then
    files_snapshots_json="$(restic snapshots --tag files --latest 1 --json)"
    if json_array_has_items "$files_snapshots_json"; then
      files_target="latest"
      files_dump_args+=(--tag files)
      if ! snapshot_contains_file "granapaca-files.tar" "${files_dump_args[@]}" -- "$files_target"; then
        log "ERROR: latest files snapshot does not contain granapaca-files.tar."
        return 1
      fi
      should_restore_files="true"
    else
      log "No files snapshot found in repository; skipping files volume restore."
    fi
  else
    log "Explicit postgres snapshot '${SNAPSHOT_ID}' requested without a files snapshot ID; skipping files volume restore."
    log "To restore files as well, pass a 2nd argument or set FILES_SNAPSHOT_ID (<snapshot_id> or 'latest')."
  fi

  CURRENT_STEP="stop_api"
  if [[ -n "$(docker compose -f "$COMPOSE_FILE" ps --status running --services 2>/dev/null | grep -x api || true)" ]]; then
    API_WAS_RUNNING="true"
    log "Stopping api container before database restore..."
    docker compose -f "$COMPOSE_FILE" stop api >/dev/null
    API_STOPPED="true"
  fi

  CURRENT_STEP="postgres_restore"
  log "Streaming snapshot '${SNAPSHOT_ID}' into PostgreSQL (${postgres_db})..."
  DB_MODIFIED="true"
  local pipe_statuses dump_status restore_status
  set +e
  restic dump "${dump_args[@]}" -- "$SNAPSHOT_ID" granapaca-postgres.dump \
    | docker compose -f "$COMPOSE_FILE" exec -T db \
      pg_restore \
        -U "$postgres_user" \
        -d "$postgres_db" \
        --clean \
        --if-exists \
        --no-owner \
        --no-privileges \
        --exit-on-error \
        --single-transaction
  pipe_statuses=("${PIPESTATUS[@]}")
  dump_status=${pipe_statuses[0]}
  restore_status=${pipe_statuses[1]}
  set -e

  if [[ "$dump_status" -ne 0 || "$restore_status" -ne 0 ]]; then
    log "ERROR: PostgreSQL restore failed (restic=${dump_status}, pg_restore=${restore_status})."
    return 1
  fi

  if [[ "$should_restore_files" == "true" ]]; then
    CURRENT_STEP="files_restore"
    log "Restoring files snapshot '${files_target}' into volume (${APPDATA_VOLUME})..."
    restore_files_volume "$files_target" "${files_dump_args[@]}"
  fi

  CURRENT_STEP="post_restore_verify"
  log "Running post-restore verification query..."
  local table_count
  table_count="$(docker compose -f "$COMPOSE_FILE" exec -T db \
    psql -U "$postgres_user" -d "$postgres_db" -tAc \
    "SELECT count(*) FROM pg_tables WHERE schemaname NOT IN ('pg_catalog', 'information_schema');")"

  if [[ -z "$table_count" || "$table_count" -eq 0 ]]; then
    log "ERROR: restore verification failed (0 user tables found)."
    return 1
  fi

  log "Restored schema summary (${table_count} tables):"
  docker compose -f "$COMPOSE_FILE" exec -T db \
    psql -U "$postgres_user" -d "$postgres_db" -c \
    "SELECT schemaname AS schema, relname AS table_name, n_live_tup AS estimated_rows
     FROM pg_stat_user_tables
     ORDER BY schemaname, relname;"

  docker compose -f "$COMPOSE_FILE" exec -T db \
    psql -U "$postgres_user" -d "$postgres_db" -tAc \
    "SELECT 'Applied DbUp migrations: ' || count(*) FROM public.schemaversions;" 2>/dev/null || true

  if [[ "$API_WAS_RUNNING" == "true" ]]; then
    CURRENT_STEP="restart_api"
    log "Restarting api container..."
    docker compose -f "$COMPOSE_FILE" start api >/dev/null
    API_STOPPED="false"
  fi

  RESTORE_SUCCEEDED="true"
  log "Restore completed and verified. Check http://127.0.0.1:8080/health and http://127.0.0.1:8080/api/v1/server-info once the API is running."
}

main "$@"
