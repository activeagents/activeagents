# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.2].define(version: 2026_12_31_000001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "account_memberships", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "role", default: "member", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["account_id", "user_id"], name: "index_account_memberships_on_account_id_and_user_id", unique: true
    t.index ["account_id"], name: "index_account_memberships_on_account_id"
    t.index ["user_id"], name: "index_account_memberships_on_user_id"
  end

  create_table "accounts", force: :cascade do |t|
    t.integer "agent_runs_limit", default: 3, null: false
    t.integer "agent_runs_this_period", default: 0, null: false
    t.datetime "checkout_expires_at"
    t.string "checkout_key"
    t.string "checkout_price_id"
    t.string "checkout_session_id"
    t.text "checkout_url"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "owner_id", null: false
    t.string "telemetry_api_key"
    t.datetime "updated_at", null: false
    t.datetime "usage_period_start"
    t.index ["owner_id"], name: "index_accounts_on_owner_id"
    t.index ["telemetry_api_key"], name: "index_accounts_on_telemetry_api_key", unique: true
  end

  create_table "active_agent_telemetry_traces", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "agent_action"
    t.string "agent_class"
    t.bigint "agent_id"
    t.bigint "agent_version_id"
    t.datetime "created_at", null: false
    t.string "environment"
    t.text "error_message"
    t.jsonb "resource_attributes", default: {}
    t.jsonb "sdk_info", default: {}
    t.string "service_name"
    t.jsonb "spans", default: []
    t.string "status", default: "UNSET"
    t.datetime "timestamp", null: false
    t.decimal "total_duration_ms"
    t.integer "total_input_tokens", default: 0
    t.integer "total_output_tokens", default: 0
    t.integer "total_thinking_tokens", default: 0
    t.string "trace_id"
    t.datetime "updated_at", null: false
    t.index ["account_id", "timestamp"], name: "idx_on_account_id_timestamp_15bb53c037"
    t.index ["account_id", "trace_id"], name: "index_active_agent_telemetry_traces_on_account_id_and_trace_id", unique: true
    t.index ["account_id"], name: "index_active_agent_telemetry_traces_on_account_id"
    t.index ["agent_class"], name: "index_active_agent_telemetry_traces_on_agent_class"
    t.index ["agent_id"], name: "index_active_agent_telemetry_traces_on_agent_id"
    t.index ["agent_version_id"], name: "index_active_agent_telemetry_traces_on_agent_version_id"
    t.index ["service_name"], name: "index_active_agent_telemetry_traces_on_service_name"
    t.index ["status"], name: "index_active_agent_telemetry_traces_on_status"
    t.index ["timestamp"], name: "index_active_agent_telemetry_traces_on_timestamp"
    t.index ["trace_id"], name: "index_active_agent_telemetry_traces_on_trace_id"
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "agent_contexts", force: :cascade do |t|
    t.string "action_name", null: false
    t.string "agent_name", null: false
    t.bigint "contextable_id"
    t.string "contextable_type"
    t.datetime "created_at", null: false
    t.text "instructions"
    t.jsonb "options", default: {}
    t.integer "total_input_tokens", default: 0
    t.integer "total_output_tokens", default: 0
    t.string "trace_id"
    t.datetime "updated_at", null: false
    t.index ["agent_name", "action_name"], name: "index_agent_contexts_on_agent_name_and_action_name"
    t.index ["contextable_type", "contextable_id"], name: "index_agent_contexts_on_contextable"
    t.index ["created_at"], name: "index_agent_contexts_on_created_at"
    t.index ["trace_id"], name: "index_agent_contexts_on_trace_id"
  end

  create_table "agent_generations", force: :cascade do |t|
    t.bigint "agent_context_id", null: false
    t.integer "cached_tokens", default: 0
    t.text "content"
    t.datetime "created_at", null: false
    t.float "duration_seconds"
    t.string "finish_reason"
    t.integer "input_tokens", default: 0
    t.string "model"
    t.integer "output_tokens", default: 0
    t.jsonb "provenance", default: {}
    t.string "provider"
    t.jsonb "raw_response"
    t.integer "reasoning_tokens", default: 0
    t.jsonb "tool_calls", default: []
    t.string "trace_id"
    t.datetime "updated_at", null: false
    t.index ["agent_context_id", "created_at"], name: "index_agent_generations_on_agent_context_id_and_created_at"
    t.index ["agent_context_id"], name: "index_agent_generations_on_agent_context_id"
    t.index ["finish_reason"], name: "index_agent_generations_on_finish_reason"
    t.index ["model"], name: "index_agent_generations_on_model"
    t.index ["trace_id"], name: "index_agent_generations_on_trace_id"
  end

  create_table "agent_memories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "memorable_id"
    t.string "memorable_type"
    t.string "scope", default: "default", null: false
    t.datetime "updated_at", null: false
    t.index ["memorable_type", "memorable_id", "scope"], name: "idx_on_memorable_type_memorable_id_scope_4cc0762a41", unique: true
    t.index ["memorable_type", "memorable_id"], name: "index_agent_memories_on_memorable"
  end

  create_table "agent_memory_entries", force: :cascade do |t|
    t.bigint "agent_memory_id", null: false
    t.string "category"
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.string "source_agent"
    t.datetime "updated_at", null: false
    t.index ["agent_memory_id", "created_at"], name: "index_agent_memory_entries_on_agent_memory_id_and_created_at"
    t.index ["agent_memory_id"], name: "index_agent_memory_entries_on_agent_memory_id"
    t.index ["category"], name: "index_agent_memory_entries_on_category"
  end

  create_table "agent_messages", force: :cascade do |t|
    t.bigint "agent_context_id", null: false
    t.jsonb "attachments", default: []
    t.text "content"
    t.string "content_checksum"
    t.datetime "created_at", null: false
    t.jsonb "metadata", default: {}
    t.jsonb "provenance", default: {}
    t.string "role", null: false
    t.jsonb "tool_arguments", default: {}
    t.string "tool_call_id"
    t.string "tool_name"
    t.jsonb "tool_result"
    t.datetime "updated_at", null: false
    t.index ["agent_context_id", "created_at"], name: "index_agent_messages_on_agent_context_id_and_created_at"
    t.index ["agent_context_id"], name: "index_agent_messages_on_agent_context_id"
    t.index ["role"], name: "index_agent_messages_on_role"
    t.index ["tool_call_id"], name: "index_agent_messages_on_tool_call_id"
  end

  create_table "agent_runs", force: :cascade do |t|
    t.string "action_name"
    t.bigint "agent_id", null: false
    t.bigint "agent_version_id"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.integer "duration_ms"
    t.text "error_backtrace"
    t.text "error_message"
    t.jsonb "input_params", default: {}
    t.text "input_prompt"
    t.integer "input_tokens"
    t.jsonb "logs", default: []
    t.text "output"
    t.jsonb "output_metadata", default: {}
    t.integer "output_tokens"
    t.datetime "started_at"
    t.integer "status", default: 0, null: false
    t.integer "total_tokens"
    t.string "trace_id"
    t.datetime "updated_at", null: false
    t.index ["agent_id"], name: "index_agent_runs_on_agent_id"
    t.index ["agent_version_id"], name: "index_agent_runs_on_agent_version_id"
    t.index ["created_at"], name: "index_agent_runs_on_created_at"
    t.index ["status"], name: "index_agent_runs_on_status"
    t.index ["trace_id"], name: "index_agent_runs_on_trace_id"
  end

  create_table "agent_templates", force: :cascade do |t|
    t.jsonb "appearance", default: {}
    t.string "category"
    t.datetime "created_at", null: false
    t.text "description"
    t.boolean "featured", default: false
    t.boolean "free_tier", default: false
    t.string "icon"
    t.jsonb "instruction_sets", default: []
    t.text "instructions"
    t.jsonb "mcp_servers", default: {}
    t.string "model", default: "gpt-4o-mini"
    t.jsonb "model_config", default: {}
    t.string "name", null: false
    t.string "preset_type"
    t.string "provider", default: "openai"
    t.boolean "public", default: true
    t.string "slug", null: false
    t.jsonb "tools", default: []
    t.datetime "updated_at", null: false
    t.integer "usage_count", default: 0
    t.index ["category"], name: "index_agent_templates_on_category"
    t.index ["featured"], name: "index_agent_templates_on_featured"
    t.index ["free_tier"], name: "index_agent_templates_on_free_tier"
    t.index ["slug"], name: "index_agent_templates_on_slug", unique: true
    t.index ["usage_count"], name: "index_agent_templates_on_usage_count"
  end

  create_table "agent_versions", force: :cascade do |t|
    t.bigint "agent_id", null: false
    t.string "change_summary"
    t.jsonb "configuration_snapshot", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "created_by"
    t.string "release_digest"
    t.string "revision"
    t.datetime "updated_at", null: false
    t.integer "version_number", default: 1, null: false
    t.index ["agent_id", "release_digest"], name: "index_agent_versions_on_agent_id_and_release_digest"
    t.index ["agent_id", "version_number"], name: "index_agent_versions_on_agent_id_and_version_number", unique: true
    t.index ["agent_id"], name: "index_agent_versions_on_agent_id"
  end

  create_table "agents", force: :cascade do |t|
    t.bigint "account_id"
    t.string "action_name"
    t.jsonb "action_prompts", default: [], null: false
    t.string "agent_class_name"
    t.jsonb "appearance", default: {}
    t.jsonb "approval_required_tools", default: []
    t.datetime "created_at", null: false
    t.text "description"
    t.datetime "first_observed_at"
    t.jsonb "instruction_sets", default: []
    t.text "instructions"
    t.datetime "last_observed_at"
    t.jsonb "mcp_servers", default: []
    t.string "model", default: "gpt-4o-mini"
    t.jsonb "model_config", default: {}
    t.string "name", null: false
    t.string "preset_type"
    t.string "provider", default: "openai"
    t.string "release_digest"
    t.jsonb "response_format", default: {}
    t.string "service_name"
    t.string "slug", null: false
    t.string "source"
    t.integer "status", default: 0, null: false
    t.jsonb "tools", default: []
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id", "service_name", "agent_class_name", "action_name"], name: "index_agents_on_observed_identity", unique: true, where: "(service_name IS NOT NULL)"
    t.index ["account_id", "slug"], name: "index_agents_on_account_id_and_slug", unique: true
    t.index ["account_id"], name: "index_agents_on_account_id"
    t.index ["provider"], name: "index_agents_on_provider"
    t.index ["status"], name: "index_agents_on_status"
    t.index ["user_id"], name: "index_agents_on_user_id"
  end

  create_table "api_keys", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "last_used_at"
    t.string "name", null: false
    t.string "token", null: false
    t.string "token_prefix", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_api_keys_on_account_id"
    t.index ["token"], name: "index_api_keys_on_token", unique: true
  end

  create_table "cap_table_entries", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.decimal "exercise_price", precision: 15, scale: 6
    t.datetime "expiration_date"
    t.datetime "grant_date"
    t.bigint "investor_id"
    t.jsonb "metadata", default: {}
    t.decimal "ownership_percent", precision: 10, scale: 6
    t.string "pulley_id"
    t.bigint "safe_agreement_id"
    t.string "security_class"
    t.string "security_type", null: false
    t.decimal "shares", precision: 15
    t.string "stakeholder_name", null: false
    t.string "stakeholder_type", null: false
    t.datetime "updated_at", null: false
    t.decimal "vested_shares", precision: 15
    t.index ["account_id"], name: "index_cap_table_entries_on_account_id"
    t.index ["investor_id"], name: "index_cap_table_entries_on_investor_id"
    t.index ["pulley_id"], name: "index_cap_table_entries_on_pulley_id"
    t.index ["safe_agreement_id"], name: "index_cap_table_entries_on_safe_agreement_id"
    t.index ["security_type"], name: "index_cap_table_entries_on_security_type"
    t.index ["stakeholder_type"], name: "index_cap_table_entries_on_stakeholder_type"
  end

  create_table "catalog_scenarios", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "enabled", default: true, null: false
    t.jsonb "expectations", default: {}
    t.string "key", null: false
    t.text "notes"
    t.jsonb "params", default: {}
    t.integer "position"
    t.boolean "production_only", default: false, null: false
    t.text "prompt", null: false
    t.bigint "scenario_set_id", null: false
    t.jsonb "tags", default: []
    t.datetime "updated_at", null: false
    t.jsonb "metadata"
    t.index ["scenario_set_id", "key"], name: "index_catalog_scenarios_on_scenario_set_id_and_key", unique: true
  end

  create_table "code_sessions", force: :cascade do |t|
    t.bigint "account_id"
    t.string "claude_session_id"
    t.text "context_note"
    t.bigint "conversation_root_id"
    t.datetime "created_at", null: false
    t.string "credential_mode"
    t.text "diff"
    t.integer "dropped_events_count", default: 0, null: false
    t.integer "duration_ms"
    t.text "error_message"
    t.bigint "evaluation_run_id"
    t.jsonb "events", default: []
    t.datetime "finished_at"
    t.jsonb "fix_item"
    t.integer "input_tokens"
    t.string "model"
    t.integer "num_turns"
    t.string "origin"
    t.integer "output_tokens"
    t.bigint "previous_code_session_id"
    t.text "prompt", null: false
    t.text "result"
    t.string "resume_session_id"
    t.string "runner", default: "claude_code", null: false
    t.string "runner_session_id"
    t.bigint "sandbox_session_id", null: false
    t.datetime "started_at"
    t.integer "status", default: 0, null: false
    t.decimal "total_cost_usd", precision: 12, scale: 6
    t.integer "turn_index", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.text "verification_error"
    t.bigint "verification_run_id"
    t.index ["account_id"], name: "index_code_sessions_on_account_id"
    t.index ["conversation_root_id"], name: "index_code_sessions_on_conversation_root_id"
    t.index ["evaluation_run_id"], name: "index_code_sessions_on_evaluation_run_id"
    t.index ["sandbox_session_id"], name: "index_code_sessions_on_sandbox_session_id"
    t.index ["user_id"], name: "index_code_sessions_on_user_id"
    t.index ["verification_run_id"], name: "index_code_sessions_on_verification_run_id"
  end

  create_table "document_access_grants", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at"
    t.datetime "granted_at", null: false
    t.bigint "investor_document_id", null: false
    t.bigint "investor_id", null: false
    t.datetime "revoked_at"
    t.datetime "updated_at", null: false
    t.index ["investor_document_id", "investor_id"], name: "idx_doc_grants_unique", unique: true
    t.index ["investor_document_id"], name: "index_document_access_grants_on_investor_document_id"
    t.index ["investor_id"], name: "index_document_access_grants_on_investor_id"
  end

  create_table "document_access_logs", force: :cascade do |t|
    t.string "action", null: false
    t.datetime "created_at", null: false
    t.integer "duration_seconds"
    t.bigint "investor_document_id", null: false
    t.bigint "investor_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.index ["created_at"], name: "index_document_access_logs_on_created_at"
    t.index ["investor_document_id", "created_at"], name: "idx_on_investor_document_id_created_at_a40801d0d5"
    t.index ["investor_document_id"], name: "index_document_access_logs_on_investor_document_id"
    t.index ["investor_id"], name: "index_document_access_logs_on_investor_id"
  end

  create_table "draft_pull_requests", force: :cascade do |t|
    t.bigint "account_id"
    t.string "base_branch"
    t.string "base_commit", null: false
    t.text "body"
    t.string "branch", null: false
    t.text "commit_message"
    t.string "compare_url"
    t.datetime "created_at", null: false
    t.string "credential_kind"
    t.boolean "draft"
    t.string "error_code"
    t.text "error_message"
    t.jsonb "files", default: []
    t.string "head_commit"
    t.datetime "last_checked_at"
    t.integer "number"
    t.string "operation", default: "create", null: false
    t.string "repository", null: false
    t.bigint "sandbox_session_id", null: false
    t.string "state"
    t.string "status", default: "queued", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "url"
    t.bigint "user_id"
    t.index ["account_id"], name: "index_draft_pull_requests_on_account"
    t.index ["sandbox_session_id"], name: "index_draft_pull_requests_on_sandbox_session"
    t.index ["user_id"], name: "index_draft_pull_requests_on_user"
  end

  create_table "evaluation_runs", force: :cascade do |t|
    t.bigint "agent_version_id"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.text "error_message"
    t.bigint "evaluation_id", null: false
    t.string "external_report_digest"
    t.string "external_run_id"
    t.string "external_tenant"
    t.integer "samples_evaluated", default: 0
    t.integer "samples_passed", default: 0
    t.jsonb "scores", default: {}
    t.jsonb "selection", default: {}
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["agent_version_id"], name: "index_evaluation_runs_on_agent_version_id"
    t.index ["evaluation_id", "created_at"], name: "index_evaluation_runs_on_evaluation_id_and_created_at"
    t.index ["evaluation_id"], name: "index_evaluation_runs_on_evaluation_id"
    t.index ["external_tenant", "external_run_id"], name: "index_evaluation_runs_on_external_identity", unique: true
    t.index ["status"], name: "index_evaluation_runs_on_status"
  end

  create_table "evaluation_scenario_results", force: :cascade do |t|
    t.bigint "agent_run_id"
    t.decimal "cost", precision: 12, scale: 6
    t.datetime "created_at", null: false
    t.jsonb "diagnosis", default: {}
    t.integer "duration_ms"
    t.text "error_message"
    t.bigint "evaluation_run_id", null: false
    t.bigint "evaluation_scenario_id", null: false
    t.string "fault"
    t.integer "input_tokens"
    t.string "model", null: false
    t.text "output"
    t.integer "output_tokens"
    t.string "provider"
    t.text "recommendation"
    t.float "score"
    t.jsonb "scores", default: {}
    t.integer "status", default: 0, null: false
    t.jsonb "tool_calls", default: []
    t.datetime "updated_at", null: false
    t.string "scoring_token"
    t.datetime "scoring_expires_at"
    t.index ["evaluation_run_id", "model"], name: "index_evaluation_scenario_results_on_run_and_model"
    t.index ["evaluation_run_id"], name: "index_evaluation_scenario_results_on_run"
    t.index ["evaluation_scenario_id"], name: "index_evaluation_scenario_results_on_scenario"
  end

  create_table "evaluation_scenarios", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "enabled", default: true, null: false
    t.bigint "evaluation_id", null: false
    t.jsonb "expectations", default: {}
    t.string "group"
    t.string "key", null: false
    t.text "notes"
    t.integer "position", default: 0, null: false
    t.text "prompt", null: false
    t.datetime "updated_at", null: false
    t.index ["evaluation_id", "group"], name: "index_evaluation_scenarios_on_evaluation_and_group"
    t.index ["evaluation_id", "key"], name: "index_evaluation_scenarios_on_evaluation_and_key", unique: true
  end

  create_table "evaluations", force: :cascade do |t|
    t.bigint "agent_id", null: false
    t.jsonb "config", default: {}, null: false
    t.datetime "created_at", null: false
    t.jsonb "criteria", default: [], null: false
    t.string "judge_kind", default: "rules", null: false
    t.string "judge_model"
    t.string "name", null: false
    t.integer "sample_size", default: 20, null: false
    t.datetime "updated_at", null: false
    t.index ["agent_id", "name"], name: "index_evaluations_on_agent_id_and_name", unique: true
    t.index ["agent_id"], name: "index_evaluations_on_agent_id"
  end

  create_table "explorations", force: :cascade do |t|
    t.bigint "account_id"
    t.bigint "agent_run_id"
    t.jsonb "budget", default: {}
    t.jsonb "candidates", default: []
    t.datetime "created_at", null: false
    t.text "error_message"
    t.bigint "evaluation_id"
    t.datetime "finished_at"
    t.bigint "project_id"
    t.bigint "sandbox_session_id"
    t.bigint "session_recording_id"
    t.string "source", default: "external", null: false
    t.string "start_url"
    t.datetime "started_at"
    t.string "status", default: "pending", null: false
    t.string "stop_reason"
    t.datetime "updated_at", null: false
    t.jsonb "usage", default: {}
    t.bigint "user_id"
    t.index ["account_id"], name: "index_explorations_on_account_id"
    t.index ["evaluation_id"], name: "index_explorations_on_evaluation_id"
    t.index ["project_id"], name: "index_explorations_on_project_id"
    t.index ["user_id"], name: "index_explorations_on_user_id"
  end

  create_table "github_connections", force: :cascade do |t|
    t.text "access_token", null: false
    t.bigint "account_id"
    t.string "avatar_url"
    t.datetime "created_at", null: false
    t.bigint "github_user_id", null: false
    t.string "login", null: false
    t.jsonb "repositories", default: []
    t.string "scopes"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_github_connections_on_account_id", unique: true
    t.index ["user_id"], name: "index_github_connections_on_user_id"
  end

  create_table "github_installations", force: :cascade do |t|
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.bigint "github_account_id", null: false
    t.string "github_account_login", null: false
    t.string "github_account_type", null: false
    t.bigint "installation_id", null: false
    t.jsonb "permissions", default: {}
    t.datetime "removed_at"
    t.jsonb "repositories", default: []
    t.string "repository_selection"
    t.datetime "suspended_at"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_github_installations_on_account"
    t.index ["installation_id"], name: "index_github_installations_on_installation", unique: true
    t.index ["user_id"], name: "index_github_installations_on_user"
  end

  create_table "github_webhook_deliveries", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "delivery_id", limit: 64, null: false
    t.string "event", limit: 64, null: false
    t.string "event_action", limit: 64
    t.bigint "installation_id"
    t.index ["created_at"], name: "index_webhook_deliveries_on_created_at"
    t.index ["delivery_id"], name: "index_webhook_deliveries_on_delivery", unique: true
  end

  create_table "input_requests", force: :cascade do |t|
    t.bigint "account_id"
    t.text "answer"
    t.jsonb "answer_schema"
    t.datetime "answered_at"
    t.bigint "answered_by_id"
    t.jsonb "arguments"
    t.text "checkpoint"
    t.datetime "created_at", null: false
    t.datetime "expires_at"
    t.string "kind", null: false
    t.jsonb "options"
    t.string "pause_key", null: false
    t.text "prompt", null: false
    t.bigint "requested_by_id"
    t.integer "status", default: 0, null: false
    t.bigint "subject_id", null: false
    t.string "subject_type", null: false
    t.string "tool_call_id"
    t.string "tool_name"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_input_requests_on_account_id"
    t.index ["pause_key"], name: "index_input_requests_on_pause_key"
    t.index ["status", "expires_at"], name: "index_input_requests_on_status_and_expires_at"
    t.index ["subject_type", "subject_id"], name: "index_input_requests_on_subject_type_and_subject_id"
    t.index ["user_id"], name: "index_input_requests_on_user_id"
  end

  create_table "interaction_feedbacks", force: :cascade do |t|
    t.text "comment"
    t.datetime "created_at", null: false
    t.string "feedback_id", limit: 128, null: false
    t.string "rating", limit: 16, null: false
    t.string "span_id", limit: 128
    t.bigint "telemetry_trace_id", null: false
    t.datetime "updated_at", null: false
    t.string "user_reference", limit: 255
    t.index ["telemetry_trace_id", "feedback_id"], name: "index_feedback_on_trace_and_feedback_id", unique: true
    t.index ["telemetry_trace_id"], name: "index_interaction_feedbacks_on_telemetry_trace_id"
  end

  create_table "investor_documents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.string "document_type", null: false
    t.string "name", null: false
    t.boolean "public_to_all_investors", default: false
    t.boolean "requires_accreditation", default: false
    t.bigint "safe_agreement_id"
    t.datetime "updated_at", null: false
    t.string "version"
    t.index ["account_id"], name: "index_investor_documents_on_account_id"
    t.index ["document_type"], name: "index_investor_documents_on_document_type"
    t.index ["safe_agreement_id"], name: "index_investor_documents_on_safe_agreement_id"
  end

  create_table "investors", force: :cascade do |t|
    t.string "access_token"
    t.datetime "access_token_expires_at"
    t.bigint "account_id", null: false
    t.string "address_line1"
    t.string "address_line2"
    t.string "city"
    t.string "country", default: "US"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "entity_name"
    t.string "entity_type"
    t.string "investor_type", default: "individual"
    t.datetime "last_accessed_at"
    t.string "legal_name"
    t.jsonb "metadata", default: {}
    t.string "name", null: false
    t.string "phone"
    t.boolean "portal_enabled", default: true
    t.string "postal_code"
    t.string "pulley_id"
    t.string "state"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["access_token"], name: "index_investors_on_access_token", unique: true
    t.index ["account_id", "email"], name: "index_investors_on_account_id_and_email", unique: true
    t.index ["account_id"], name: "index_investors_on_account_id"
    t.index ["pulley_id"], name: "index_investors_on_pulley_id"
    t.index ["user_id"], name: "index_investors_on_user_id"
  end

  create_table "mcp_server_configs", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.string "url", limit: 2048, null: false
    t.text "secret_headers"
    t.boolean "enabled", default: true, null: false
    t.datetime "last_tested_at"
    t.string "last_test_status"
    t.text "last_test_error"
    t.jsonb "tool_names", default: []
    t.bigint "account_id"
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_mcp_server_configs_on_account"
    t.index ["user_id"], name: "index_mcp_server_configs_on_user"
  end

  create_table "newsletter_subscriptions", force: :cascade do |t|
    t.datetime "confirmed_at"
    t.datetime "consented_at", null: false
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.datetime "synced_at"
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_newsletter_subscriptions_on_email_address", unique: true
  end

  create_table "pay_charges", force: :cascade do |t|
    t.integer "amount", null: false
    t.integer "amount_refunded"
    t.integer "application_fee_amount"
    t.datetime "created_at", null: false
    t.string "currency"
    t.bigint "customer_id", null: false
    t.jsonb "data"
    t.jsonb "metadata"
    t.string "processor_id", null: false
    t.string "stripe_account"
    t.bigint "subscription_id"
    t.datetime "updated_at", null: false
    t.index ["customer_id", "processor_id"], name: "index_pay_charges_on_customer_id_and_processor_id", unique: true
    t.index ["subscription_id"], name: "index_pay_charges_on_subscription_id"
  end

  create_table "pay_customers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "data"
    t.boolean "default"
    t.datetime "deleted_at", precision: nil
    t.bigint "owner_id"
    t.string "owner_type"
    t.string "processor", null: false
    t.string "processor_id"
    t.string "stripe_account"
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id", "deleted_at"], name: "pay_customer_owner_index", unique: true
    t.index ["processor", "processor_id"], name: "index_pay_customers_on_processor_and_processor_id", unique: true
  end

  create_table "pay_merchants", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "data"
    t.boolean "default"
    t.bigint "owner_id"
    t.string "owner_type"
    t.string "processor", null: false
    t.string "processor_id"
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id", "processor"], name: "index_pay_merchants_on_owner_type_and_owner_id_and_processor"
  end

  create_table "pay_payment_methods", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "customer_id", null: false
    t.jsonb "data"
    t.boolean "default"
    t.string "processor_id", null: false
    t.string "stripe_account"
    t.string "type"
    t.datetime "updated_at", null: false
    t.index ["customer_id", "processor_id"], name: "index_pay_payment_methods_on_customer_id_and_processor_id", unique: true
  end

  create_table "pay_subscriptions", force: :cascade do |t|
    t.decimal "application_fee_percent", precision: 8, scale: 2
    t.datetime "created_at", null: false
    t.datetime "current_period_end", precision: nil
    t.datetime "current_period_start", precision: nil
    t.bigint "customer_id", null: false
    t.jsonb "data"
    t.datetime "ends_at", precision: nil
    t.jsonb "metadata"
    t.boolean "metered"
    t.string "name", null: false
    t.string "pause_behavior"
    t.datetime "pause_resumes_at", precision: nil
    t.datetime "pause_starts_at", precision: nil
    t.string "payment_method_id"
    t.string "processor_id", null: false
    t.string "processor_plan", null: false
    t.integer "quantity", default: 1, null: false
    t.string "status", null: false
    t.string "stripe_account"
    t.datetime "trial_ends_at", precision: nil
    t.datetime "updated_at", null: false
    t.index ["customer_id", "processor_id"], name: "index_pay_subscriptions_on_customer_id_and_processor_id", unique: true
    t.index ["metered"], name: "index_pay_subscriptions_on_metered"
    t.index ["pause_starts_at"], name: "index_pay_subscriptions_on_pause_starts_at"
  end

  create_table "pay_webhooks", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "event"
    t.string "event_type"
    t.string "processor"
    t.datetime "updated_at", null: false
  end

  create_table "plan_offers", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "billing_starts_at"
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "interval", null: false
    t.bigint "plan_id", null: false
    t.integer "price_cents", null: false
    t.datetime "redeemed_at"
    t.datetime "revoked_at"
    t.string "stripe_price_id", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_plan_offers_on_account_id"
    t.index ["plan_id"], name: "index_plan_offers_on_plan_id"
  end

  create_table "plans", force: :cascade do |t|
    t.boolean "active", default: true
    t.integer "annual_price_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.jsonb "features", default: {}
    t.integer "included_seats", default: 1
    t.integer "included_workspaces", default: 0
    t.jsonb "limits", default: {}, null: false
    t.boolean "listed", default: true, null: false
    t.string "name", null: false
    t.integer "price_cents", default: 0, null: false
    t.string "slug", null: false
    t.string "stripe_annual_price_id"
    t.string "stripe_monthly_price_id"
    t.integer "trial_days", default: 0
    t.datetime "updated_at", null: false
    t.index ["active"], name: "index_plans_on_active"
    t.index ["slug"], name: "index_plans_on_slug", unique: true
  end

  create_table "pro_access_events", force: :cascade do |t|
    t.string "action", null: false
    t.bigint "actor_id"
    t.datetime "created_at", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "notified_at"
    t.bigint "pro_access_grant_id", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_pro_access_events_on_actor_id"
    t.index ["pro_access_grant_id"], name: "index_pro_access_events_on_pro_access_grant_id"
  end

  create_table "pro_access_grants", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "expiration_recorded_at"
    t.datetime "expires_at"
    t.bigint "granted_by_id", null: false
    t.text "reason", null: false
    t.date "review_on", null: false
    t.datetime "revoked_at"
    t.string "source", null: false
    t.datetime "starts_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_pro_access_grants_on_account_id", unique: true
    t.index ["granted_by_id"], name: "index_pro_access_grants_on_granted_by_id"
  end

  create_table "project_secrets", force: :cascade do |t|
    t.bigint "account_id"
    t.datetime "consented_at"
    t.datetime "created_at", null: false
    t.string "kind", default: "env", null: false
    t.string "name", null: false
    t.bigint "project_id", null: false
    t.string "provider"
    t.bigint "set_by_id"
    t.string "source", default: "entered", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.text "value"
    t.index ["account_id"], name: "index_project_secrets_on_account_id"
    t.index ["project_id", "name"], name: "index_project_secrets_on_project_id_and_name", unique: true
    t.index ["user_id"], name: "index_project_secrets_on_user_id"
  end

  create_table "projects", force: :cascade do |t|
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.bigint "current_sandbox_session_id"
    t.string "default_ref"
    t.bigint "evaluation_id"
    t.string "install_state", default: "detected", null: false
    t.string "name", null: false
    t.string "repository", null: false
    t.jsonb "settings", default: {}
    t.string "start_url", default: "/", null: false
    t.string "status", default: "draft", null: false
    t.bigint "target_agent_id"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_projects_on_account_id"
    t.index ["current_sandbox_session_id"], name: "index_projects_on_current_sandbox_session_id"
    t.index ["target_agent_id"], name: "index_projects_on_target_agent_id"
    t.index ["user_id"], name: "index_projects_on_user_id"
  end

  create_table "provider_keys", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "api_key"
    t.datetime "created_at", null: false
    t.string "credential", null: false
    t.string "provider", null: false
    t.string "scope_key", default: "organization", null: false
    t.bigint "set_by_id"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id", "provider"], name: "index_provider_keys_on_account_id_and_provider", unique: true
    t.index ["account_id", "scope_key", "provider"], name: "index_provider_keys_on_scope", unique: true
    t.index ["account_id"], name: "index_provider_keys_on_account_id"
  end

  create_table "recording_actions", force: :cascade do |t|
    t.string "action_type", null: false
    t.datetime "created_at", null: false
    t.string "dom_snapshot_key"
    t.json "metadata", default: {}
    t.string "screenshot_key"
    t.string "selector"
    t.integer "sequence", null: false
    t.bigint "session_recording_id", null: false
    t.integer "timestamp_ms", null: false
    t.datetime "updated_at", null: false
    t.text "value"
    t.index ["session_recording_id", "sequence"], name: "index_recording_actions_on_session_recording_id_and_sequence", unique: true
    t.index ["session_recording_id"], name: "index_recording_actions_on_session_recording_id"
  end

  create_table "recording_events", force: :cascade do |t|
    t.bigint "account_id"
    t.integer "batch_index", default: 0, null: false
    t.integer "byte_size", default: 0, null: false
    t.bigint "clock_offset_ms", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "event_count", default: 0, null: false
    t.string "kind", null: false
    t.datetime "occurred_from", null: false
    t.datetime "occurred_to", null: false
    t.binary "payload"
    t.bigint "session_recording_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_recording_events_on_account_id"
    t.index ["session_recording_id", "occurred_from", "batch_index"], name: "idx_on_session_recording_id_occurred_from_batch_ind_7d097c7e15"
    t.index ["user_id"], name: "index_recording_events_on_user_id"
  end

  create_table "recording_snapshots", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "file_size_bytes"
    t.integer "height"
    t.bigint "recording_action_id"
    t.bigint "session_recording_id", null: false
    t.string "snapshot_type", null: false
    t.string "storage_key", null: false
    t.datetime "updated_at", null: false
    t.integer "width"
    t.index ["recording_action_id"], name: "index_recording_snapshots_on_recording_action_id"
    t.index ["session_recording_id"], name: "index_recording_snapshots_on_session_recording_id"
    t.index ["storage_key"], name: "index_recording_snapshots_on_storage_key", unique: true
  end

  create_table "safe_agreements", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "atlas_safe_id"
    t.datetime "cancelled_at"
    t.decimal "conversion_price_per_share", precision: 15, scale: 6
    t.string "conversion_round_name"
    t.decimal "conversion_shares", precision: 15
    t.datetime "converted_at"
    t.datetime "created_at", null: false
    t.decimal "discount_percent", precision: 5, scale: 2
    t.decimal "investment_amount", precision: 15, scale: 2, null: false
    t.bigint "investor_id", null: false
    t.jsonb "metadata", default: {}
    t.boolean "pro_rata_rights", default: false
    t.string "pulley_id"
    t.string "safe_type", default: "post_money"
    t.datetime "sent_at"
    t.datetime "signed_at"
    t.string "status", default: "draft"
    t.datetime "updated_at", null: false
    t.decimal "valuation_cap", precision: 15, scale: 2
    t.index ["account_id"], name: "index_safe_agreements_on_account_id"
    t.index ["atlas_safe_id"], name: "index_safe_agreements_on_atlas_safe_id"
    t.index ["investor_id"], name: "index_safe_agreements_on_investor_id"
    t.index ["pulley_id"], name: "index_safe_agreements_on_pulley_id"
    t.index ["status"], name: "index_safe_agreements_on_status"
  end

  create_table "sandbox_runs", force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.integer "duration_ms"
    t.text "error"
    t.text "result"
    t.json "screenshots", default: []
    t.datetime "started_at"
    t.integer "status", default: 0, null: false
    t.text "task", null: false
    t.integer "tokens_used", default: 0
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_sandbox_runs_on_created_at"
    t.index ["status"], name: "index_sandbox_runs_on_status"
  end

  create_table "sandbox_sessions", force: :cascade do |t|
    t.bigint "account_id"
    t.bigint "agent_template_id"
    t.string "browser_live_url"
    t.string "browser_mcp_url"
    t.string "browser_mode"
    t.datetime "browser_started_at"
    t.string "browser_status"
    t.text "browser_token"
    t.bigint "claude_login_user_id"
    t.string "cloud_run_job_id"
    t.string "cloud_run_url"
    t.datetime "created_at", null: false
    t.text "error_message"
    t.datetime "expires_at"
    t.bigint "github_installation_id"
    t.datetime "last_activity_at"
    t.integer "max_runs", default: 10
    t.jsonb "mcp_servers", default: []
    t.bigint "project_id"
    t.string "repository"
    t.string "repository_ref"
    t.jsonb "runs", default: []
    t.integer "runs_count", default: 0
    t.text "runtime_mcp_token"
    t.string "runtime_mcp_url"
    t.string "sandbox_type", default: "playwright_mcp"
    t.string "session_id", null: false
    t.integer "status", default: 0
    t.integer "timeout_seconds", default: 300
    t.integer "total_duration_ms", default: 0
    t.integer "total_tokens", default: 0
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_sandbox_sessions_on_account_id"
    t.index ["agent_template_id"], name: "index_sandbox_sessions_on_agent_template_id"
    t.index ["cloud_run_job_id"], name: "index_sandbox_sessions_on_cloud_run_job_id"
    t.index ["expires_at"], name: "index_sandbox_sessions_on_expires_at"
    t.index ["github_installation_id"], name: "index_sandbox_sessions_on_github_installation"
    t.index ["project_id"], name: "index_sandbox_sessions_on_project_id"
    t.index ["sandbox_type"], name: "index_sandbox_sessions_on_sandbox_type"
    t.index ["session_id"], name: "index_sandbox_sessions_on_session_id", unique: true
    t.index ["status"], name: "index_sandbox_sessions_on_status"
    t.index ["user_id"], name: "index_sandbox_sessions_on_user_id"
  end

  create_table "scenario_catalogs", force: :cascade do |t|
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.text "description"
    t.string "digest"
    t.text "document"
    t.string "key", null: false
    t.jsonb "metadata", default: {}
    t.string "name", null: false
    t.string "source_kind", default: "upload", null: false
    t.string "source_path"
    t.datetime "synced_at"
    t.string "synced_digest"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_scenario_catalogs_on_account_id"
    t.index ["key"], name: "index_scenario_catalogs_on_key"
    t.index ["user_id"], name: "index_scenario_catalogs_on_user_id"
  end

  create_table "scenario_products", force: :cascade do |t|
    t.bigint "agent_id"
    t.string "agent_name"
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.jsonb "metadata", default: {}
    t.string "name", null: false
    t.integer "position"
    t.bigint "project_id"
    t.bigint "scenario_catalog_id", null: false
    t.datetime "updated_at", null: false
    t.jsonb "criteria"
    t.jsonb "pass"
    t.index ["agent_id"], name: "index_scenario_products_on_agent_id"
    t.index ["project_id"], name: "index_scenario_products_on_project_id"
    t.index ["scenario_catalog_id", "key"], name: "index_scenario_products_on_scenario_catalog_id_and_key", unique: true
  end

  create_table "scenario_sets", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "criteria", default: []
    t.text "description"
    t.bigint "evaluation_id"
    t.jsonb "judge", default: {}
    t.string "key", null: false
    t.jsonb "metadata", default: {}
    t.string "name", null: false
    t.integer "position"
    t.bigint "scenario_product_id", null: false
    t.datetime "updated_at", null: false
    t.jsonb "pass"
    t.index ["evaluation_id"], name: "index_scenario_sets_on_evaluation_id"
    t.index ["scenario_product_id", "key"], name: "index_scenario_sets_on_scenario_product_id_and_key", unique: true
  end

  create_table "session_recordings", force: :cascade do |t|
    t.bigint "account_id"
    t.integer "action_count", default: 0
    t.bigint "agent_context_id"
    t.bigint "agent_run_id"
    t.datetime "created_at", null: false
    t.integer "dropped_event_count", default: 0, null: false
    t.integer "duration_ms"
    t.bigint "event_bytes", default: 0, null: false
    t.integer "event_count", default: 0, null: false
    t.string "ingest_token_digest"
    t.datetime "ingest_token_expires_at"
    t.json "metadata", default: {}
    t.string "name"
    t.bigint "sandbox_session_id"
    t.string "source"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["account_id"], name: "index_session_recordings_on_account_id"
    t.index ["agent_context_id"], name: "index_session_recordings_on_agent_context_id"
    t.index ["agent_run_id"], name: "index_session_recordings_on_agent_run_id"
    t.index ["ingest_token_digest"], name: "index_session_recordings_on_ingest_token_digest", unique: true
    t.index ["sandbox_session_id"], name: "index_session_recordings_on_sandbox_session_id"
    t.index ["user_id"], name: "index_session_recordings_on_user_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["account_id"], name: "index_sessions_on_account_id"
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "timeline_videos", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.float "end_offset"
    t.integer "position"
    t.float "start_offset"
    t.datetime "updated_at", null: false
    t.bigint "video_id", null: false
    t.bigint "video_timeline_id", null: false
    t.index ["video_id"], name: "index_timeline_videos_on_video_id"
    t.index ["video_timeline_id"], name: "index_timeline_videos_on_video_timeline_id"
  end

  create_table "user_identities", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email"
    t.string "login"
    t.string "provider", null: false
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["provider", "uid"], name: "index_user_identities_on_provider_and_uid", unique: true
    t.index ["user_id", "provider"], name: "index_user_identities_on_user_id_and_provider", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.string "company_name"
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.datetime "email_verification_sent_at"
    t.string "email_verification_token"
    t.boolean "email_verified", default: false, null: false
    t.string "first_name"
    t.string "job_title"
    t.string "last_name"
    t.string "password_digest", null: false
    t.boolean "password_set", default: true, null: false
    t.boolean "profile_completed", default: false, null: false
    t.string "signup_source"
    t.boolean "synced_to_resend", default: false, null: false
    t.datetime "updated_at", null: false
    t.index ["admin"], name: "index_users_on_admin"
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["email_verification_token"], name: "index_users_on_email_verification_token", unique: true
  end

  create_table "video_events", force: :cascade do |t|
    t.float "confidence"
    t.datetime "created_at", null: false
    t.text "description"
    t.float "duration"
    t.string "event_type"
    t.string "keyframe_path"
    t.jsonb "metadata"
    t.float "timestamp"
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "video_id", null: false
    t.index ["video_id"], name: "index_video_events_on_video_id"
  end

  create_table "video_timelines", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_video_timelines_on_user_id"
  end

  create_table "videos", force: :cascade do |t|
    t.datetime "analyzed_at"
    t.datetime "created_at", null: false
    t.text "description"
    t.float "duration"
    t.float "fps"
    t.integer "height"
    t.string "source_path"
    t.string "status"
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.integer "width"
    t.index ["user_id"], name: "index_videos_on_user_id"
  end

  create_table "workspace_invitations", force: :cascade do |t|
    t.datetime "accepted_at"
    t.bigint "accepted_by_id"
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.string "delivery_error"
    t.string "delivery_state", default: "draft", null: false
    t.integer "delivery_version", default: 0, null: false
    t.string "email_address", null: false
    t.datetime "grant_expires_at"
    t.bigint "invited_by_id", null: false
    t.text "reason"
    t.date "review_on"
    t.datetime "revoked_at"
    t.string "role"
    t.datetime "sent_at"
    t.string "source", default: "retainer_pilot", null: false
    t.string "token_digest"
    t.datetime "token_expires_at"
    t.datetime "updated_at", null: false
    t.string "workspace_name", null: false
    t.index ["accepted_by_id"], name: "index_workspace_invitations_on_accepted_by_id"
    t.index ["account_id", "email_address"], name: "index_pending_teammate_invitation_email", unique: true, where: "((role IS NOT NULL) AND (accepted_at IS NULL) AND (revoked_at IS NULL))"
    t.index ["account_id"], name: "index_workspace_invitations_on_account_id"
    t.index ["email_address"], name: "index_pending_pilot_invitation_email", unique: true, where: "((role IS NULL) AND (accepted_at IS NULL) AND (revoked_at IS NULL))"
    t.index ["invited_by_id"], name: "index_workspace_invitations_on_invited_by_id"
    t.index ["token_digest"], name: "index_workspace_invitations_on_token_digest", unique: true
    t.check_constraint "role IS NULL OR (role::text = ANY (ARRAY['admin'::character varying::text, 'member'::character varying::text]))", name: "workspace_invitations_role_allowed"
    t.check_constraint "role IS NULL OR account_id IS NOT NULL", name: "workspace_invitations_teammate_account"
  end

  add_foreign_key "account_memberships", "accounts"
  add_foreign_key "account_memberships", "users"
  add_foreign_key "accounts", "users", column: "owner_id"
  add_foreign_key "active_agent_telemetry_traces", "accounts"
  add_foreign_key "active_agent_telemetry_traces", "agents"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "agent_generations", "agent_contexts"
  add_foreign_key "agent_memory_entries", "agent_memories"
  add_foreign_key "agent_messages", "agent_contexts"
  add_foreign_key "agent_runs", "agents"
  add_foreign_key "agent_versions", "agents"
  add_foreign_key "agents", "users"
  add_foreign_key "api_keys", "accounts"
  add_foreign_key "cap_table_entries", "accounts"
  add_foreign_key "cap_table_entries", "investors"
  add_foreign_key "cap_table_entries", "safe_agreements"
  add_foreign_key "document_access_grants", "investor_documents"
  add_foreign_key "document_access_grants", "investors"
  add_foreign_key "document_access_logs", "investor_documents"
  add_foreign_key "document_access_logs", "investors"
  add_foreign_key "evaluation_runs", "evaluations"
  add_foreign_key "evaluations", "agents"
  add_foreign_key "interaction_feedbacks", "active_agent_telemetry_traces", column: "telemetry_trace_id", on_delete: :cascade
  add_foreign_key "investor_documents", "accounts"
  add_foreign_key "investor_documents", "safe_agreements"
  add_foreign_key "investors", "accounts"
  add_foreign_key "investors", "users"
  add_foreign_key "pay_charges", "pay_customers", column: "customer_id"
  add_foreign_key "pay_charges", "pay_subscriptions", column: "subscription_id"
  add_foreign_key "pay_payment_methods", "pay_customers", column: "customer_id"
  add_foreign_key "pay_subscriptions", "pay_customers", column: "customer_id"
  add_foreign_key "plan_offers", "accounts"
  add_foreign_key "plan_offers", "plans"
  add_foreign_key "pro_access_events", "pro_access_grants"
  add_foreign_key "pro_access_events", "users", column: "actor_id"
  add_foreign_key "pro_access_grants", "accounts"
  add_foreign_key "pro_access_grants", "users", column: "granted_by_id"
  add_foreign_key "provider_keys", "accounts"
  add_foreign_key "recording_actions", "session_recordings"
  add_foreign_key "recording_snapshots", "recording_actions"
  add_foreign_key "recording_snapshots", "session_recordings"
  add_foreign_key "safe_agreements", "accounts"
  add_foreign_key "safe_agreements", "investors"
  add_foreign_key "sandbox_sessions", "agent_templates"
  add_foreign_key "sandbox_sessions", "users"
  add_foreign_key "session_recordings", "agent_runs"
  add_foreign_key "session_recordings", "sandbox_sessions"
  add_foreign_key "sessions", "accounts", on_delete: :nullify
  add_foreign_key "sessions", "users"
  add_foreign_key "timeline_videos", "video_timelines"
  add_foreign_key "timeline_videos", "videos"
  add_foreign_key "user_identities", "users"
  add_foreign_key "video_events", "videos"
  add_foreign_key "video_timelines", "users"
  add_foreign_key "videos", "users"
  add_foreign_key "workspace_invitations", "accounts"
  add_foreign_key "workspace_invitations", "users", column: "accepted_by_id"
  add_foreign_key "workspace_invitations", "users", column: "invited_by_id"
end
