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

ActiveRecord::Schema[7.1].define(version: 2027_03_31_100000) do
  # These extensions should be enabled to support this database
  enable_extension "pg_stat_statements"
  enable_extension "pg_trgm"
  enable_extension "pgcrypto"
  enable_extension "plpgsql"
  enable_extension "vector"

  create_table "access_tokens", force: :cascade do |t|
    t.string "owner_type"
    t.bigint "owner_id"
    t.string "token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id"], name: "index_access_tokens_on_owner_type_and_owner_id"
    t.index ["token"], name: "index_access_tokens_on_token", unique: true
  end

  create_table "account_saml_settings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "sso_url"
    t.text "certificate"
    t.string "sp_entity_id"
    t.string "idp_entity_id"
    t.json "role_mappings", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "metadata_url"
    t.datetime "metadata_refreshed_at"
    t.index ["account_id"], name: "index_account_saml_settings_on_account_id"
  end

  create_table "account_users", force: :cascade do |t|
    t.bigint "account_id"
    t.bigint "user_id"
    t.integer "role", default: 0
    t.bigint "inviter_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "active_at", precision: nil
    t.integer "availability", default: 0, null: false
    t.boolean "auto_offline", default: true, null: false
    t.bigint "custom_role_id"
    t.bigint "agent_capacity_policy_id"
    t.boolean "accepts_conversations", default: true, null: false
    t.boolean "accepts_calls", default: true, null: false
    t.string "systems", default: ["chat", "social"], null: false, array: true
    t.index ["account_id", "user_id"], name: "uniq_user_id_per_account_id", unique: true
    t.index ["account_id"], name: "index_account_users_on_account_id"
    t.index ["agent_capacity_policy_id"], name: "index_account_users_on_agent_capacity_policy_id"
    t.index ["custom_role_id"], name: "index_account_users_on_custom_role_id"
    t.index ["user_id"], name: "index_account_users_on_user_id"
  end

  create_table "accounts", id: :serial, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "locale", default: 0
    t.string "domain", limit: 100
    t.string "support_email", limit: 100
    t.bigint "feature_flags", default: 0, null: false
    t.integer "auto_resolve_duration"
    t.jsonb "limits", default: {}
    t.jsonb "custom_attributes", default: {}
    t.integer "status", default: 0
    t.jsonb "internal_attributes", default: {}, null: false
    t.jsonb "settings", default: {}
    t.bigint "feature_flags_ext_1", default: 0, null: false
    t.index ["status"], name: "index_accounts_on_status"
  end

  create_table "action_mailbox_inbound_emails", force: :cascade do |t|
    t.integer "status", default: 0, null: false
    t.string "message_id", null: false
    t.string "message_checksum", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id", "message_checksum"], name: "index_action_mailbox_inbound_emails_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", precision: nil, null: false
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "agent_bot_inboxes", force: :cascade do |t|
    t.integer "inbox_id"
    t.integer "agent_bot_id"
    t.integer "status", default: 0
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "account_id"
  end

  create_table "agent_bots", force: :cascade do |t|
    t.string "name"
    t.string "description"
    t.string "outgoing_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "account_id"
    t.integer "bot_type", default: 0
    t.jsonb "bot_config", default: {}
    t.string "secret"
    t.index ["account_id"], name: "index_agent_bots_on_account_id"
  end

  create_table "agent_capacity_policies", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 255, null: false
    t.text "description"
    t.jsonb "exclusion_rules", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_agent_capacity_policies_on_account_id"
  end

  create_table "agent_sessions", force: :cascade do |t|
    t.integer "session_type", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.string "result_type"
    t.bigint "result_id"
    t.bigint "account_id", null: false
    t.bigint "assistant_id", null: false
    t.bigint "user_id"
    t.string "llm_model"
    t.float "credits_consumed"
    t.jsonb "faq_ids", default: []
    t.jsonb "document_ids", default: []
    t.jsonb "scenario_ids", default: []
    t.jsonb "run_context", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "cited_document_ids", default: [], null: false
    t.jsonb "used_faq_ids", default: [], null: false
    t.index ["account_id", "result_type", "result_id"], name: "idx_on_account_id_result_type_result_id_ca66c00cd7"
    t.index ["account_id", "session_type", "created_at"], name: "idx_on_account_id_session_type_created_at_c20a14bd4e"
    t.index ["account_id", "subject_type", "subject_id"], name: "idx_on_account_id_subject_type_subject_id_6d60963b3d"
    t.index ["account_id"], name: "index_agent_sessions_on_account_id"
    t.index ["assistant_id"], name: "index_agent_sessions_on_assistant_id"
    t.index ["cited_document_ids"], name: "index_agent_sessions_on_cited_document_ids", using: :gin
    t.index ["document_ids"], name: "index_agent_sessions_on_document_ids", using: :gin
    t.index ["used_faq_ids"], name: "index_agent_sessions_on_used_faq_ids", using: :gin
    t.index ["user_id"], name: "index_agent_sessions_on_user_id"
  end

  create_table "applied_slas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "sla_policy_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "sla_status", default: 0
    t.datetime "completed_at"
    t.index ["account_id", "sla_policy_id", "conversation_id"], name: "index_applied_slas_on_account_sla_policy_conversation", unique: true
    t.index ["account_id"], name: "index_applied_slas_on_account_id"
    t.index ["conversation_id"], name: "index_applied_slas_on_conversation_id"
    t.index ["sla_policy_id"], name: "index_applied_slas_on_sla_policy_id"
  end

  create_table "article_embeddings", force: :cascade do |t|
    t.bigint "article_id", null: false
    t.text "term", null: false
    t.vector "embedding", limit: 1536
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["embedding"], name: "index_article_embeddings_on_embedding", using: :ivfflat
  end

  create_table "article_versions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "article_id", null: false
    t.bigint "user_id"
    t.string "title"
    t.text "content"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_article_versions_on_account_id"
    t.index ["article_id", "created_at"], name: "index_article_versions_on_article_id_and_created_at"
  end

  create_table "articles", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "portal_id", null: false
    t.integer "category_id"
    t.integer "folder_id"
    t.string "title"
    t.text "description"
    t.text "content"
    t.integer "status"
    t.integer "views"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "author_id"
    t.bigint "associated_article_id"
    t.jsonb "meta", default: {}
    t.string "slug", null: false
    t.integer "position"
    t.string "locale", default: "en", null: false
    t.string "draft_title"
    t.text "draft_content"
    t.index ["account_id"], name: "index_articles_on_account_id"
    t.index ["associated_article_id"], name: "index_articles_on_associated_article_id"
    t.index ["author_id"], name: "index_articles_on_author_id"
    t.index ["category_id"], name: "index_articles_on_category_id"
    t.index ["portal_id"], name: "index_articles_on_portal_id"
    t.index ["slug"], name: "index_articles_on_slug", unique: true
    t.index ["status"], name: "index_articles_on_status"
    t.index ["views"], name: "index_articles_on_views"
  end

  create_table "assignment_policies", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 255, null: false
    t.text "description"
    t.integer "assignment_order", default: 0, null: false
    t.integer "conversation_priority", default: 0, null: false
    t.integer "fair_distribution_limit", default: 100, null: false
    t.integer "fair_distribution_window", default: 3600, null: false
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "exclude_older_than_hours", default: 168
    t.index ["account_id", "name"], name: "index_assignment_policies_on_account_id_and_name", unique: true
    t.index ["account_id"], name: "index_assignment_policies_on_account_id"
    t.index ["enabled"], name: "index_assignment_policies_on_enabled"
  end

  create_table "attachments", id: :serial, force: :cascade do |t|
    t.integer "file_type", default: 0
    t.string "external_url"
    t.float "coordinates_lat", default: 0.0
    t.float "coordinates_long", default: 0.0
    t.integer "message_id", null: false
    t.integer "account_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "fallback_title"
    t.string "extension"
    t.jsonb "meta", default: {}
    t.index ["account_id"], name: "index_attachments_on_account_id"
    t.index ["message_id"], name: "index_attachments_on_message_id"
  end

  create_table "audits", force: :cascade do |t|
    t.bigint "auditable_id"
    t.string "auditable_type"
    t.bigint "associated_id"
    t.string "associated_type"
    t.bigint "user_id"
    t.string "user_type"
    t.string "username"
    t.string "action"
    t.jsonb "audited_changes"
    t.integer "version", default: 0
    t.string "comment"
    t.string "remote_address"
    t.string "request_uuid"
    t.datetime "created_at", precision: nil
    t.string "city"
    t.string "country"
    t.string "country_code"
    t.index ["associated_type", "associated_id", "created_at"], name: "index_audits_on_associated_and_created_at"
    t.index ["associated_type", "associated_id"], name: "associated_index"
    t.index ["auditable_type", "auditable_id", "version"], name: "auditable_index"
    t.index ["created_at"], name: "index_audits_on_created_at"
    t.index ["request_uuid"], name: "index_audits_on_request_uuid"
    t.index ["user_id", "user_type"], name: "user_index"
  end

  create_table "automation_rule_pending_executions", force: :cascade do |t|
    t.bigint "automation_rule_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "account_id", null: false
    t.bigint "message_id"
    t.datetime "due_at", null: false
    t.string "episode_key", null: false
    t.integer "status", default: 0, null: false
    t.string "skip_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_automation_rule_pending_executions_on_account_id"
    t.index ["automation_rule_id", "conversation_id", "episode_key"], name: "uniq_automation_pending_execution_episode", unique: true
    t.index ["automation_rule_id"], name: "index_automation_rule_pending_executions_on_automation_rule_id"
    t.index ["conversation_id"], name: "index_automation_rule_pending_executions_on_conversation_id"
    t.index ["status", "due_at"], name: "index_automation_rule_pending_executions_on_status_and_due_at"
    t.index ["status", "updated_at"], name: "index_automation_pending_executions_on_status_and_updated_at"
  end

  create_table "automation_rules", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.text "description"
    t.string "event_name", null: false
    t.jsonb "conditions", default: "{}", null: false
    t.jsonb "actions", default: "{}", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "active", default: true, null: false
    t.integer "execution_delay"
    t.bigint "monitor_id"
    t.datetime "monitor_event_activated_at"
    t.index ["account_id"], name: "index_automation_rules_on_account_id"
    t.index ["monitor_id"], name: "index_automation_rules_on_monitor_id"
  end

  create_table "calls", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "message_id"
    t.bigint "accepted_by_agent_id"
    t.string "provider_call_id", null: false
    t.integer "provider", default: 0, null: false
    t.integer "direction", null: false
    t.string "status", default: "ringing", null: false
    t.datetime "started_at"
    t.integer "duration_seconds"
    t.string "end_reason"
    t.jsonb "meta", default: {}
    t.text "transcript"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "ring_state", default: {}, null: false
    t.index ["account_id", "contact_id"], name: "index_calls_on_account_id_and_contact_id"
    t.index ["account_id", "conversation_id"], name: "index_calls_on_account_id_and_conversation_id"
    t.index ["account_id", "created_at"], name: "index_calls_on_account_id_and_created_at"
    t.index ["message_id"], name: "index_calls_on_message_id"
    t.index ["provider", "created_at"], name: "index_calls_ringing_on_provider_and_created_at", where: "((status)::text = 'ringing'::text)"
    t.index ["provider", "provider_call_id"], name: "index_calls_on_provider_and_provider_call_id", unique: true
  end

  create_table "campaign_recipients", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "campaign_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "inbox_id", null: false
    t.string "source_id"
    t.integer "status", default: 0, null: false
    t.string "error_code"
    t.string "error_title"
    t.text "error_message"
    t.text "message_content"
    t.datetime "sent_at"
    t.datetime "delivered_at"
    t.datetime "read_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "contact_inbox_id"
    t.datetime "send_attempted_at"
    t.index ["account_id", "campaign_id"], name: "index_campaign_recipients_on_account_id_and_campaign_id"
    t.index ["account_id"], name: "index_campaign_recipients_on_account_id"
    t.index ["campaign_id", "contact_id"], name: "index_campaign_recipients_on_campaign_id_and_contact_id", unique: true
    t.index ["campaign_id", "status"], name: "index_campaign_recipients_on_campaign_id_and_status"
    t.index ["campaign_id"], name: "index_campaign_recipients_on_campaign_id"
    t.index ["contact_id"], name: "index_campaign_recipients_on_contact_id"
    t.index ["contact_inbox_id"], name: "index_campaign_recipients_on_contact_inbox_id"
    t.index ["inbox_id"], name: "index_campaign_recipients_on_inbox_id"
    t.index ["source_id"], name: "index_campaign_recipients_on_source_id", unique: true, where: "(source_id IS NOT NULL)"
  end

  create_table "campaigns", force: :cascade do |t|
    t.integer "display_id", null: false
    t.string "title", null: false
    t.text "description"
    t.text "message", null: false
    t.integer "sender_id"
    t.boolean "enabled", default: true
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.jsonb "trigger_rules", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "campaign_type", default: 0, null: false
    t.integer "campaign_status", default: 0, null: false
    t.jsonb "audience", default: []
    t.datetime "scheduled_at", precision: nil
    t.boolean "trigger_only_during_business_hours", default: false
    t.jsonb "template_params"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.bigint "whatsapp_cursor"
    t.index ["account_id"], name: "index_campaigns_on_account_id"
    t.index ["campaign_status"], name: "index_campaigns_on_campaign_status"
    t.index ["campaign_type"], name: "index_campaigns_on_campaign_type"
    t.index ["inbox_id"], name: "index_campaigns_on_inbox_id"
    t.index ["scheduled_at"], name: "index_campaigns_on_scheduled_at"
  end

  create_table "canned_responses", id: :serial, force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "short_code"
    t.text "content"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "visibility", default: 0, null: false
    t.bigint "created_by_id"
  end

  create_table "captain_assistant_responses", force: :cascade do |t|
    t.string "question", null: false
    t.text "answer", null: false
    t.vector "embedding", limit: 1536
    t.bigint "assistant_id", null: false
    t.bigint "documentable_id"
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "status", default: 1, null: false
    t.string "documentable_type"
    t.boolean "edited", default: false, null: false
    t.index ["account_id"], name: "index_captain_assistant_responses_on_account_id"
    t.index ["assistant_id"], name: "index_captain_assistant_responses_on_assistant_id"
    t.index ["documentable_id", "documentable_type"], name: "idx_cap_asst_resp_on_documentable"
    t.index ["status"], name: "index_captain_assistant_responses_on_status"
  end

  create_table "captain_assistants", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "account_id", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "config", default: {}, null: false
    t.jsonb "response_guidelines", default: []
    t.jsonb "guardrails", default: []
    t.index ["account_id"], name: "index_captain_assistants_on_account_id"
  end

  create_table "captain_custom_tools", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "slug", null: false
    t.string "title", null: false
    t.text "description"
    t.string "http_method", default: "GET", null: false
    t.text "endpoint_url", null: false
    t.text "request_template"
    t.text "response_template"
    t.string "auth_type", default: "none"
    t.jsonb "auth_config", default: {}
    t.jsonb "param_schema", default: []
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "assistant_id"
    t.jsonb "headers", default: {}, null: false
    t.jsonb "source_metadata"
    t.jsonb "settings", default: {}, null: false
    t.index ["account_id"], name: "index_captain_custom_tools_on_account_id"
    t.index ["assistant_id", "slug"], name: "index_captain_custom_tools_on_assistant_id_and_slug", unique: true
  end

  create_table "captain_documents", force: :cascade do |t|
    t.string "name"
    t.text "external_link", null: false
    t.text "content"
    t.bigint "assistant_id", null: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "metadata", default: {}
    t.integer "sync_status"
    t.datetime "last_synced_at"
    t.datetime "last_sync_attempted_at"
    t.index "assistant_id, md5(external_link)", name: "idx_captain_documents_on_assistant_id_and_external_link_md5", unique: true
    t.index ["account_id", "assistant_id", "sync_status", "last_synced_at"], name: "idx_captain_documents_on_account_assistant_sync_stats"
    t.index ["account_id", "sync_status"], name: "index_captain_documents_on_account_id_and_sync_status"
    t.index ["account_id"], name: "index_captain_documents_on_account_id"
    t.index ["assistant_id"], name: "index_captain_documents_on_assistant_id"
    t.index ["status"], name: "index_captain_documents_on_status"
  end

  create_table "captain_faq_observations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "faq_suggestion_id"
    t.string "generated_question", null: false
    t.text "generated_answer", null: false
    t.string "language", default: "en", null: false
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_faq_observations_on_account_id"
    t.index ["conversation_id", "faq_suggestion_id"], name: "idx_captain_faq_observations_on_conversation_and_suggestion", unique: true, where: "(faq_suggestion_id IS NOT NULL)"
    t.index ["conversation_id"], name: "index_captain_faq_observations_on_conversation_id"
    t.index ["faq_suggestion_id"], name: "index_captain_faq_observations_on_faq_suggestion_id"
  end

  create_table "captain_faq_suggestions", force: :cascade do |t|
    t.string "question", null: false
    t.text "answer", null: false
    t.vector "embedding", limit: 1536
    t.bigint "assistant_id", null: false
    t.bigint "account_id", null: false
    t.string "language", default: "en", null: false
    t.integer "source_count", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_faq_suggestions_on_account_id"
    t.index ["account_id", "assistant_id", "status", "language"], name: "idx_cap_faq_suggestions_on_account_assistant_status_language"
    t.index ["assistant_id"], name: "index_captain_faq_suggestions_on_assistant_id"
    t.index ["embedding"], name: "vector_idx_captain_faq_suggestions_embedding", opclass: :vector_cosine_ops, using: :ivfflat
  end

  create_table "captain_inboxes", force: :cascade do |t|
    t.bigint "captain_assistant_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["captain_assistant_id", "inbox_id"], name: "index_captain_inboxes_on_captain_assistant_id_and_inbox_id", unique: true
    t.index ["captain_assistant_id"], name: "index_captain_inboxes_on_captain_assistant_id"
    t.index ["inbox_id"], name: "index_captain_inboxes_on_inbox_id"
  end

  create_table "captain_mcp_servers", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "assistant_id", null: false
    t.text "url", null: false
    t.string "name", null: false
    t.string "auth_type", default: "none", null: false
    t.string "auth_header"
    t.jsonb "auth_config", default: {}
    t.jsonb "oauth_credentials", default: {}
    t.string "status", default: "active", null: false
    t.text "last_error"
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_mcp_servers_on_account_id"
    t.index ["assistant_id", "url"], name: "index_captain_mcp_servers_on_assistant_id_and_url", unique: true
  end

  create_table "captain_mcp_tools", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "mcp_server_id", null: false
    t.string "name", null: false
    t.string "captain_name", null: false
    t.jsonb "approved_definition", default: {}, null: false
    t.string "approved_digest", null: false
    t.jsonb "param_sources", default: {}, null: false
    t.jsonb "settings", default: {}, null: false
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "review_state", default: "current", null: false
    t.index ["account_id"], name: "index_captain_mcp_tools_on_account_id"
    t.index ["captain_name"], name: "index_captain_mcp_tools_on_captain_name", unique: true
    t.index ["mcp_server_id", "name"], name: "index_captain_mcp_tools_on_mcp_server_id_and_name", unique: true
  end

  create_table "captain_message_reports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "message_id", null: false
    t.bigint "user_id", null: false
    t.string "report_reason", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_message_reports_on_account_id"
    t.index ["conversation_id"], name: "index_captain_message_reports_on_conversation_id"
    t.index ["message_id"], name: "index_captain_message_reports_on_message_id"
    t.index ["user_id"], name: "index_captain_message_reports_on_user_id"
  end

  create_table "captain_scenarios", force: :cascade do |t|
    t.string "title"
    t.text "description"
    t.text "instruction"
    t.jsonb "tools", default: []
    t.boolean "enabled", default: true, null: false
    t.bigint "assistant_id", null: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_scenarios_on_account_id"
    t.index ["assistant_id", "enabled"], name: "index_captain_scenarios_on_assistant_id_and_enabled"
    t.index ["assistant_id"], name: "index_captain_scenarios_on_assistant_id"
    t.index ["enabled"], name: "index_captain_scenarios_on_enabled"
  end

  create_table "categories", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "portal_id", null: false
    t.string "name"
    t.text "description"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "locale", default: "en"
    t.string "slug", null: false
    t.bigint "parent_category_id"
    t.bigint "associated_category_id"
    t.string "icon", default: ""
    t.string "icon_color", default: ""
    t.index ["associated_category_id"], name: "index_categories_on_associated_category_id"
    t.index ["locale", "account_id"], name: "index_categories_on_locale_and_account_id"
    t.index ["locale"], name: "index_categories_on_locale"
    t.index ["parent_category_id"], name: "index_categories_on_parent_category_id"
    t.index ["slug", "locale", "portal_id"], name: "index_categories_on_slug_and_locale_and_portal_id", unique: true
  end

  create_table "channel_api", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "webhook_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "identifier"
    t.string "hmac_token"
    t.boolean "hmac_mandatory", default: false
    t.jsonb "additional_attributes", default: {}
    t.string "secret"
    t.index ["hmac_token"], name: "index_channel_api_on_hmac_token", unique: true
    t.index ["identifier"], name: "index_channel_api_on_identifier", unique: true
  end

  create_table "channel_email", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "email", null: false
    t.string "forward_to_email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "imap_enabled", default: false
    t.string "imap_address", default: ""
    t.integer "imap_port", default: 0
    t.string "imap_login", default: ""
    t.string "imap_password", default: ""
    t.boolean "imap_enable_ssl", default: true
    t.boolean "smtp_enabled", default: false
    t.string "smtp_address", default: ""
    t.integer "smtp_port", default: 0
    t.string "smtp_login", default: ""
    t.string "smtp_password", default: ""
    t.string "smtp_domain", default: ""
    t.boolean "smtp_enable_starttls_auto", default: true
    t.string "smtp_authentication", default: "login"
    t.string "smtp_openssl_verify_mode", default: "none"
    t.boolean "smtp_enable_ssl_tls", default: false
    t.jsonb "provider_config", default: {}
    t.string "provider"
    t.string "imap_authentication", default: "plain"
    t.boolean "verified_for_sending", default: false, null: false
    t.index ["email"], name: "index_channel_email_on_email", unique: true
    t.index ["forward_to_email"], name: "index_channel_email_on_forward_to_email", unique: true
  end

  create_table "channel_facebook_pages", id: :serial, force: :cascade do |t|
    t.string "page_id", null: false
    t.string "user_access_token", null: false
    t.string "page_access_token", null: false
    t.integer "account_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "instagram_id"
    t.string "provider_name"
    t.jsonb "messenger_profile", default: {}, null: false
    t.index ["page_id", "account_id"], name: "index_channel_facebook_pages_on_page_id_and_account_id", unique: true
    t.index ["page_id"], name: "index_channel_facebook_pages_on_page_id"
  end

  create_table "channel_instagram", force: :cascade do |t|
    t.string "access_token", null: false
    t.datetime "expires_at"
    t.integer "account_id", null: false
    t.string "instagram_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider_name"
    t.string "auth_type", default: "instagram_login", null: false
    t.string "configuration_id"
    t.index ["instagram_id"], name: "index_channel_instagram_on_instagram_id", unique: true
  end

  create_table "channel_line", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "line_channel_id", null: false
    t.string "line_channel_secret", null: false
    t.string "line_channel_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["line_channel_id"], name: "index_channel_line_on_line_channel_id", unique: true
  end

  create_table "channel_sms", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "phone_number", null: false
    t.string "provider", default: "default"
    t.jsonb "provider_config", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "secret"
    t.boolean "callback_auth_enforced", default: true, null: false
    t.index ["phone_number"], name: "index_channel_sms_on_phone_number", unique: true
  end

  create_table "channel_telegram", force: :cascade do |t|
    t.string "bot_name"
    t.integer "account_id", null: false
    t.string "bot_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bot_token"], name: "index_channel_telegram_on_bot_token", unique: true
  end

  create_table "channel_tiktok", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "business_id", null: false
    t.string "access_token", null: false
    t.datetime "expires_at", null: false
    t.string "refresh_token", null: false
    t.datetime "refresh_token_expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider_name"
    t.index ["business_id"], name: "index_channel_tiktok_on_business_id", unique: true
  end

  create_table "channel_twilio_sms", force: :cascade do |t|
    t.string "phone_number"
    t.string "auth_token", null: false
    t.string "account_sid", null: false
    t.integer "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "medium", default: 0
    t.string "messaging_service_sid"
    t.string "api_key_sid"
    t.jsonb "content_templates", default: {}
    t.datetime "content_templates_last_updated"
    t.boolean "voice_enabled", default: false, null: false
    t.string "twiml_app_sid"
    t.string "api_key_secret"
    t.jsonb "provider_config", default: {}
    t.index ["account_sid", "phone_number"], name: "index_channel_twilio_sms_on_account_sid_and_phone_number", unique: true
    t.index ["messaging_service_sid"], name: "index_channel_twilio_sms_on_messaging_service_sid", unique: true
    t.index ["phone_number"], name: "index_channel_twilio_sms_on_phone_number", unique: true
  end

  create_table "channel_twilio_voice", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "phone_number", null: false
    t.string "account_sid", null: false
    t.text "auth_token", null: false
    t.string "api_key_sid", null: false
    t.text "api_key_secret", null: false
    t.string "twiml_app_sid", null: false
    t.string "webhook_token", null: false
    t.boolean "recording_enabled", default: false, null: false
    t.integer "ring_seconds", default: 25, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "ai_voice_settings", default: {}, null: false
    t.jsonb "menu_settings", default: {}, null: false
    t.index ["account_id"], name: "index_channel_twilio_voice_on_account_id"
    t.index ["phone_number"], name: "index_channel_twilio_voice_on_phone_number", unique: true
    t.index ["webhook_token"], name: "index_channel_twilio_voice_on_webhook_token", unique: true
  end

  create_table "channel_twitter_profiles", force: :cascade do |t|
    t.string "profile_id", null: false
    t.string "twitter_access_token", null: false
    t.string "twitter_access_token_secret", null: false
    t.integer "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "tweets_enabled", default: true
    t.index ["account_id", "profile_id"], name: "index_channel_twitter_profiles_on_account_id_and_profile_id", unique: true
  end

  create_table "channel_web_widgets", id: :serial, force: :cascade do |t|
    t.string "website_url"
    t.integer "account_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "website_token"
    t.string "widget_color", default: "#1f93ff"
    t.string "welcome_title"
    t.string "welcome_tagline"
    t.integer "feature_flags", default: 7, null: false
    t.integer "reply_time", default: 0
    t.string "hmac_token"
    t.boolean "pre_chat_form_enabled", default: false
    t.jsonb "pre_chat_form_options", default: {}
    t.boolean "hmac_mandatory", default: false
    t.boolean "continuity_via_email", default: true, null: false
    t.text "allowed_domains", default: ""
    t.index ["hmac_token"], name: "index_channel_web_widgets_on_hmac_token", unique: true
    t.index ["website_token"], name: "index_channel_web_widgets_on_website_token", unique: true
  end

  create_table "channel_whatsapp", force: :cascade do |t|
    t.integer "account_id", null: false
    t.text "business_management_token"
    t.string "phone_number", null: false
    t.string "provider", default: "default"
    t.jsonb "provider_config", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "message_templates", default: {}
    t.datetime "message_templates_last_updated", precision: nil
    t.jsonb "phone_number_health", default: {}, null: false
    t.datetime "phone_number_health_checked_at"
    t.string "phone_number_health_error", limit: 500
    t.index ["phone_number_health_checked_at"], name: "index_channel_whatsapp_on_phone_number_health_checked_at"
    t.index ["phone_number"], name: "index_channel_whatsapp_on_phone_number", unique: true
  end

  create_table "companies", force: :cascade do |t|
    t.string "name", null: false
    t.string "domain"
    t.text "description"
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "contacts_count"
    t.jsonb "additional_attributes", default: {}
    t.jsonb "custom_attributes", default: {}
    t.datetime "last_activity_at", precision: nil
    t.index ["account_id", "domain"], name: "index_companies_on_account_and_domain", unique: true, where: "(domain IS NOT NULL)"
    t.index ["account_id"], name: "index_companies_on_account_id"
    t.index ["name", "account_id"], name: "index_companies_on_name_and_account_id"
  end

  create_table "contact_blacklist_entries", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id"
    t.bigint "created_by_id"
    t.string "reason", limit: 500
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_contact_blacklist_entries_on_account_id_and_created_at"
    t.index ["contact_id"], name: "index_contact_blacklist_entries_on_contact_id", unique: true
    t.index ["created_by_id"], name: "index_contact_blacklist_entries_on_created_by_id"
  end

  create_table "contact_blacklist_identities", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_blacklist_entry_id", null: false
    t.string "digest", limit: 64, null: false
    t.index ["account_id", "digest"], name: "index_contact_blacklist_identities_on_account_id_and_digest"
    t.index ["contact_blacklist_entry_id", "digest"], name: "index_contact_blacklist_identities_on_entry_and_digest", unique: true
  end

  create_table "contact_identity_signing_keys", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "secret", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_contact_identity_signing_keys_on_account_id"
    t.index ["inbox_id"], name: "index_contact_identity_signing_keys_on_inbox_id"
  end

  create_table "contact_inboxes", force: :cascade do |t|
    t.bigint "contact_id"
    t.bigint "inbox_id"
    t.text "source_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "hmac_verified", default: false
    t.string "pubsub_token"
    t.index ["contact_id"], name: "index_contact_inboxes_on_contact_id"
    t.index ["contact_id", "inbox_id"], name: "index_contact_inboxes_on_contact_id_and_inbox_id"
    t.index ["inbox_id", "source_id"], name: "index_contact_inboxes_on_inbox_id_and_source_id", unique: true
    t.index ["inbox_id"], name: "index_contact_inboxes_on_inbox_id"
    t.index ["pubsub_token"], name: "index_contact_inboxes_on_pubsub_token", unique: true
    t.index ["source_id"], name: "index_contact_inboxes_on_source_id"
  end

  create_table "contacts", id: :serial, force: :cascade do |t|
    t.string "name", default: ""
    t.string "email"
    t.string "phone_number"
    t.integer "account_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.jsonb "additional_attributes", default: {}
    t.string "identifier"
    t.jsonb "custom_attributes", default: {}
    t.datetime "last_activity_at", precision: nil
    t.integer "contact_type", default: 0
    t.string "middle_name", default: ""
    t.string "last_name", default: ""
    t.string "location", default: ""
    t.string "country_code", default: ""
    t.boolean "blocked", default: false, null: false
    t.bigint "company_id"
    t.jsonb "verified_attributes", default: {}, null: false
    t.string "whatsapp_name"
    t.string "internal_name"
    t.datetime "typed_link_at"
    t.index "lower((email)::text), account_id", name: "index_contacts_on_lower_email_account_id"
    t.index ["account_id", "contact_type"], name: "index_contacts_on_account_id_and_contact_type"
    t.index ["account_id", "email", "phone_number", "identifier"], name: "index_contacts_on_nonempty_fields", where: "(((email)::text <> ''::text) OR ((phone_number)::text <> ''::text) OR ((identifier)::text <> ''::text))"
    t.index ["account_id", "last_activity_at"], name: "index_contacts_on_account_id_and_last_activity_at", order: { last_activity_at: "DESC NULLS LAST" }
    t.index ["account_id"], name: "index_contacts_on_account_id"
    t.index ["account_id"], name: "index_resolved_contact_account_id", where: "(((email)::text <> ''::text) OR ((phone_number)::text <> ''::text) OR ((identifier)::text <> ''::text))"
    t.index ["blocked"], name: "index_contacts_on_blocked"
    t.index ["company_id"], name: "index_contacts_on_company_id"
    t.index ["email", "account_id"], name: "uniq_email_per_account_contact", unique: true
    t.index ["identifier", "account_id"], name: "uniq_identifier_per_account_contact", unique: true
    t.index ["name", "email", "phone_number", "identifier"], name: "index_contacts_on_name_email_phone_number_identifier", opclass: :gin_trgm_ops, using: :gin
    t.index ["phone_number", "account_id"], name: "index_contacts_on_phone_number_and_account_id"
  end

  create_table "conversation_attendance_notices", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "user_id", null: false
    t.bigint "actor_id"
    t.string "kind", null: false
    t.string "outcome"
    t.bigint "note_message_id"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id"], name: "index_attendance_notices_open_by_person", where: "(closed_at IS NULL)"
    t.index ["actor_id"], name: "index_conversation_attendance_notices_on_actor_id"
    t.index ["conversation_id", "user_id"], name: "index_attendance_notices_open_invites", unique: true, where: "(((kind)::text = 'invite'::text) AND (closed_at IS NULL))"
    t.index ["conversation_id"], name: "index_conversation_attendance_notices_on_conversation_id"
    t.index ["user_id"], name: "index_conversation_attendance_notices_on_user_id"
  end

  create_table "conversation_co_assignees", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "user_id", null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id"], name: "index_conversation_co_assignees_on_account_id_and_user_id"
    t.index ["conversation_id", "user_id"], name: "index_conversation_co_assignees_on_conversation_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_conversation_co_assignees_on_user_id"
  end

  create_table "conversation_exports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "user_id"
    t.integer "status", default: 0, null: false
    t.jsonb "options", default: {}, null: false
    t.integer "messages_count"
    t.string "content_sha256", limit: 64
    t.string "file_sha256", limit: 64
    t.bigint "file_size"
    t.string "error_message"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_conversation_exports_on_account_id_and_created_at"
    t.index ["conversation_id", "created_at"], name: "index_conversation_exports_on_conversation_id_and_created_at"
    t.index ["expires_at"], name: "index_conversation_exports_on_expires_at", where: "(status = 2)"
  end

  create_table "conversation_monitor_automation_deliveries", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "monitor_id", null: false
    t.bigint "automation_rule_id", null: false
    t.bigint "conversation_id", null: false
    t.string "status", default: "pending", null: false
    t.string "skip_reason"
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_monitor_automation_deliveries_on_account_id"
    t.index ["automation_rule_id", "monitor_id", "conversation_id"], name: "index_monitor_automation_deliveries_unique", unique: true
    t.index ["automation_rule_id"], name: "idx_on_automation_rule_id_c6ed670e50"
    t.index ["conversation_id"], name: "idx_on_conversation_id_ea2ef1d691"
    t.index ["monitor_id"], name: "index_conversation_monitor_automation_deliveries_on_monitor_id"
    t.index ["status", "updated_at"], name: "index_monitor_automation_deliveries_sweep"
  end

  create_table "conversation_monitor_daily_usages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.date "usage_date", null: false
    t.integer "calls_count", default: 0, null: false
    t.datetime "limit_reached_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "usage_date"], name: "index_monitor_daily_usage_unique", unique: true
    t.check_constraint "calls_count >= 0", name: "monitor_daily_usage_nonnegative"
  end

  create_table "conversation_monitor_evaluations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "monitor_id", null: false
    t.bigint "conversation_id", null: false
    t.string "status", default: "pending", null: false
    t.bigint "input_revision", default: 0, null: false
    t.bigint "generation", default: 0, null: false
    t.bigint "requested_version"
    t.float "score"
    t.string "model"
    t.string "error_code"
    t.datetime "matched_at"
    t.datetime "evaluated_at"
    t.datetime "first_matched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_monitor_evaluations_on_account_id"
    t.index ["conversation_id"], name: "index_conversation_monitor_evaluations_on_conversation_id"
    t.index ["monitor_id", "conversation_id"], name: "index_monitor_evaluations_unique", unique: true
    t.index ["monitor_id", "status", "conversation_id"], name: "index_monitor_evaluations_status"
    t.index ["monitor_id"], name: "index_conversation_monitor_evaluations_on_monitor_id"
  end

  create_table "conversation_monitor_scans", force: :cascade do |t|
    t.bigint "monitor_id", null: false
    t.string "kind", null: false
    t.bigint "collection_version", null: false
    t.datetime "started_at", null: false
    t.datetime "ended_at", null: false
    t.bigint "cursor", default: 0, null: false
    t.datetime "enumerated_at"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["monitor_id", "collection_version", "kind"], name: "index_monitor_scans_version_kind", unique: true
    t.index ["monitor_id"], name: "index_monitor_scans_initial", unique: true, where: "((kind)::text = 'initial'::text)"
  end

  create_table "conversation_monitor_work_items", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "revision", default: 0, null: false
    t.bigint "processed_revision", default: 0, null: false
    t.bigint "full_history_revision", default: 0, null: false
    t.bigint "generation", default: 0, null: false
    t.datetime "due_at"
    t.string "lease_token"
    t.datetime "lease_expires_at"
    t.integer "attempts", default: 0, null: false
    t.string "error_code"
    t.datetime "requested_at"
    t.datetime "activity_at"
    t.bigint "live_activity_revision", default: 0, null: false
    t.datetime "live_activity_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_monitor_work_items_on_account_id"
    t.index ["conversation_id"], name: "index_conversation_monitor_work_items_on_conversation_id", unique: true
    t.index ["due_at"], name: "index_monitor_work_due", where: "(due_at IS NOT NULL)"
  end

  create_table "conversation_monitors", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "name", null: false
    t.text "condition", null: false
    t.string "model", null: false
    t.float "threshold", null: false
    t.datetime "history_since", null: false
    t.datetime "paused_at"
    t.datetime "resumed_at"
    t.datetime "deleted_at"
    t.bigint "data_revision", default: 0, null: false
    t.bigint "collection_version", default: 0, null: false
    t.datetime "recheck_requested_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "icon", default: "chat-3-line", null: false
    t.string "icon_color", default: "#3B82F6", null: false
    t.string "slack_channel_id"
    t.index ["account_id"], name: "index_conversation_monitors_on_account_id"
    t.index ["user_id"], name: "index_conversation_monitors_on_user_id"
  end

  create_table "conversation_outcomes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "assistant_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "first_captain_reply_at"
    t.datetime "last_captain_reply_at"
    t.integer "captain_reply_count", default: 0, null: false
    t.datetime "first_human_reply_at"
    t.datetime "handoff_at"
    t.string "handoff_reason_category"
    t.datetime "resolved_at"
    t.integer "csat_rating"
    t.datetime "csat_received_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "episode_trigger", default: "initial", null: false
    t.datetime "started_at", null: false
    t.datetime "ended_at"
    t.index ["account_id", "assistant_id", "handoff_at"], name: "idx_conversation_outcomes_on_assistant_handoff_at"
    t.index ["account_id", "assistant_id", "resolved_at"], name: "idx_conversation_outcomes_on_assistant_resolved_at"
    t.index ["account_id", "assistant_id", "started_at"], name: "idx_conversation_outcomes_on_assistant_started_at"
    t.index ["account_id", "conversation_id", "started_at"], name: "idx_conversation_outcomes_unique_boundary", unique: true
    t.index ["account_id", "conversation_id"], name: "idx_conversation_outcomes_initial_episode", unique: true, where: "((episode_trigger)::text = 'initial'::text)"
    t.index ["account_id", "conversation_id"], name: "idx_conversation_outcomes_open_episode", unique: true, where: "(ended_at IS NULL)"
    t.index ["account_id"], name: "index_conversation_outcomes_on_account_id"
    t.index ["assistant_id"], name: "index_conversation_outcomes_on_assistant_id"
    t.index ["conversation_id"], name: "index_conversation_outcomes_on_conversation_id"
    t.index ["inbox_id"], name: "index_conversation_outcomes_on_inbox_id"
  end

  create_table "conversation_participants", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_participants_on_account_id"
    t.index ["conversation_id"], name: "index_conversation_participants_on_conversation_id"
    t.index ["user_id", "conversation_id"], name: "index_conversation_participants_on_user_id_and_conversation_id", unique: true
    t.index ["user_id"], name: "index_conversation_participants_on_user_id"
  end

  create_table "conversation_reads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "user_id", null: false
    t.datetime "read_at", null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "read_at"], name: "index_conversation_reads_on_account_id_and_read_at"
    t.index ["conversation_id", "user_id", "read_at"], name: "index_conversation_reads_on_conversation_user_read"
  end

  create_table "conversation_reminders", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "user_id", null: false
    t.bigint "created_by_id"
    t.datetime "remind_at", null: false
    t.text "note"
    t.integer "status", default: 0, null: false
    t.boolean "cancel_on_reply", default: false, null: false
    t.datetime "armed_at", null: false
    t.datetime "notified_at"
    t.datetime "completed_at"
    t.string "cancelled_reason", limit: 40
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_by_id", "status"], name: "idx_on_account_id_created_by_id_status_d235ddbc4a"
    t.index ["account_id", "user_id", "status", "remind_at"], name: "idx_on_account_id_user_id_status_remind_at_c511e2ac27"
    t.index ["conversation_id", "status"], name: "index_conversation_reminders_on_conversation_id_and_status"
    t.index ["status", "remind_at"], name: "index_conversation_reminders_on_status_and_remind_at"
  end

  create_table "conversation_video_calls", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "created_by_id"
    t.bigint "ended_by_id"
    t.string "token", limit: 64, null: false
    t.integer "status", default: 0, null: false
    t.datetime "expires_at", null: false
    t.datetime "guest_joined_at"
    t.datetime "ended_at"
    t.string "end_reason", limit: 20
    t.boolean "link_sent", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "display_id"
    t.bigint "message_id"
    t.index ["account_id", "created_at"], name: "index_conversation_video_calls_on_account_id_and_created_at"
    t.index ["account_id", "display_id"], name: "index_conversation_video_calls_on_account_id_and_display_id", unique: true
    t.index ["conversation_id", "status"], name: "index_conversation_video_calls_on_conversation_id_and_status"
    t.index ["token"], name: "index_conversation_video_calls_on_token", unique: true
  end

  create_table "conversations", id: :serial, force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "inbox_id", null: false
    t.integer "status", default: 0, null: false
    t.integer "assignee_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.bigint "contact_id"
    t.integer "display_id", null: false
    t.datetime "contact_last_seen_at", precision: nil
    t.datetime "agent_last_seen_at", precision: nil
    t.jsonb "additional_attributes", default: {}
    t.bigint "contact_inbox_id"
    t.uuid "uuid", default: -> { "gen_random_uuid()" }, null: false
    t.string "identifier"
    t.datetime "last_activity_at", precision: nil, default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.bigint "team_id"
    t.bigint "campaign_id"
    t.datetime "snoozed_until", precision: nil
    t.jsonb "custom_attributes", default: {}
    t.datetime "assignee_last_seen_at", precision: nil
    t.datetime "first_reply_created_at", precision: nil
    t.integer "priority"
    t.bigint "sla_policy_id"
    t.datetime "waiting_since"
    t.text "cached_label_list"
    t.bigint "assignee_agent_bot_id"
    t.string "ai_assignee_type"
    t.datetime "status_changed_at"
    t.datetime "last_message_at"
    t.boolean "group_chat", default: false, null: false
    t.index ["account_id", "display_id"], name: "index_conversations_on_account_id_and_display_id", unique: true
    t.index ["account_id", "id"], name: "index_conversations_on_id_and_account_id"
    t.index ["account_id", "inbox_id"], name: "index_conversations_on_group_chat", where: "group_chat"
    t.index ["account_id", "inbox_id", "status", "assignee_id"], name: "conv_acid_inbid_stat_asgnid_idx"
    t.index ["account_id", "last_message_at", "display_id"], name: "index_conversations_on_account_newest_message", order: { last_message_at: "DESC NULLS LAST", display_id: :desc }
    t.index ["account_id", "last_message_at", "display_id"], name: "index_conversations_on_account_oldest_message"
    t.index ["account_id", "status", "created_at"], name: "index_conversations_on_account_id_status_created_at"
    t.index ["account_id"], name: "index_conversations_on_account_id"
    t.index ["assignee_id", "account_id"], name: "index_conversations_on_assignee_id_and_account_id"
    t.index ["campaign_id"], name: "index_conversations_on_campaign_id"
    t.index ["contact_id"], name: "index_conversations_on_contact_id"
    t.index ["contact_inbox_id"], name: "index_conversations_on_contact_inbox_id"
    t.index ["created_at"], name: "index_conversations_on_created_at"
    t.index ["first_reply_created_at"], name: "index_conversations_on_first_reply_created_at"
    t.index ["identifier", "account_id"], name: "index_conversations_on_identifier_and_account_id"
    t.index ["inbox_id"], name: "index_conversations_on_inbox_id"
    t.index ["priority"], name: "index_conversations_on_priority"
    t.index ["sla_policy_id"], name: "index_conversations_on_sla_policy_id", where: "(sla_policy_id IS NOT NULL)"
    t.index ["status", "account_id"], name: "index_conversations_on_status_and_account_id"
    t.index ["status", "priority"], name: "index_conversations_on_status_and_priority"
    t.index ["team_id"], name: "index_conversations_on_team_id"
    t.index ["uuid"], name: "index_conversations_on_uuid", unique: true
    t.index ["waiting_since"], name: "index_conversations_on_waiting_since"
  end

  create_table "copilot_action_items", force: :cascade do |t|
    t.bigint "copilot_run_id", null: false
    t.bigint "record_id", null: false
    t.string "status", null: false
    t.string "error"
    t.integer "attempts", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["copilot_run_id", "record_id"], name: "index_copilot_action_items_on_copilot_run_id_and_record_id", unique: true
  end

  create_table "copilot_messages", force: :cascade do |t|
    t.bigint "copilot_thread_id", null: false
    t.bigint "account_id", null: false
    t.jsonb "message", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "message_type", default: 0
    t.index ["account_id"], name: "index_copilot_messages_on_account_id"
    t.index ["copilot_thread_id"], name: "index_copilot_messages_on_copilot_thread_id"
  end

  create_table "copilot_review_findings", force: :cascade do |t|
    t.bigint "copilot_run_id", null: false
    t.bigint "conversation_id", null: false
    t.string "status", null: false
    t.boolean "matched", default: false, null: false
    t.string "category"
    t.text "reason"
    t.float "screening_score"
    t.jsonb "evidence_message_ids", default: [], null: false
    t.jsonb "reviewed_message_ids", default: [], null: false
    t.boolean "history_truncated", default: false, null: false
    t.integer "attempts", default: 0, null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["copilot_run_id", "conversation_id"], name: "index_copilot_findings_on_run_and_conversation", unique: true
  end

  create_table "copilot_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "copilot_thread_id", null: false
    t.bigint "copilot_message_id"
    t.bigint "copilot_tool_call_id"
    t.bigint "source_run_id"
    t.string "type", null: false
    t.string "status", default: "queued", null: false
    t.jsonb "context", default: {}, null: false
    t.jsonb "transcript", default: {}, null: false
    t.decimal "total_cost_usd", precision: 16, scale: 10, default: "0.0", null: false
    t.boolean "cost_complete", default: true, null: false
    t.datetime "lease_until"
    t.string "lease_token"
    t.integer "attempts", default: 0, null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_copilot_runs_on_account_id"
    t.index ["copilot_message_id"], name: "index_copilot_runs_on_copilot_message_id", unique: true
    t.index ["copilot_thread_id"], name: "index_copilot_runs_on_copilot_thread_id"
    t.index ["copilot_tool_call_id"], name: "index_copilot_runs_on_copilot_tool_call_id", unique: true
    t.index ["source_run_id"], name: "index_copilot_runs_on_source_run_id"
    t.index ["status"], name: "index_copilot_runs_awaiting_approval", where: "((status)::text = 'awaiting_approval'::text)"
    t.index ["status"], name: "index_copilot_runs_claimable", where: "((status)::text = ANY ((ARRAY['queued'::character varying, 'running'::character varying])::text[]))"
    t.index ["user_id"], name: "index_copilot_runs_on_user_id"
  end

  create_table "copilot_threads", force: :cascade do |t|
    t.string "title", null: false
    t.bigint "user_id", null: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "assistant_id"
    t.index ["account_id"], name: "index_copilot_threads_on_account_id"
    t.index ["assistant_id"], name: "index_copilot_threads_on_assistant_id"
    t.index ["user_id"], name: "index_copilot_threads_on_user_id"
  end

  create_table "copilot_tool_calls", force: :cascade do |t|
    t.bigint "copilot_run_id", null: false
    t.string "call_id", null: false
    t.string "name", null: false
    t.string "status", default: "queued", null: false
    t.jsonb "arguments", default: {}, null: false
    t.jsonb "result"
    t.integer "attempts", default: 0, null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["copilot_run_id", "call_id"], name: "index_copilot_tool_calls_on_copilot_run_id_and_call_id", unique: true
    t.index ["status"], name: "index_copilot_tool_calls_running", where: "((status)::text = 'running'::text)"
  end

  create_table "crm_ad_accounts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "platform", limit: 20, null: false
    t.string "external_id", limit: 64, null: false
    t.string "name", limit: 255
    t.string "currency", limit: 3
    t.string "time_zone", limit: 64
    t.boolean "enabled", default: false, null: false
    t.string "sync_status", limit: 20, default: "pending", null: false
    t.string "sync_error", limit: 255
    t.datetime "access_alerted_at"
    t.datetime "last_synced_at"
    t.datetime "retry_at"
    t.date "synced_through"
    t.date "history_start"
    t.date "history_loaded_from"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "login_external_id", limit: 64
    t.index ["account_id", "platform", "external_id"], name: "index_crm_ad_accounts_on_account_platform_external", unique: true
  end

  create_table "crm_ad_clicks", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "ad_id", null: false
    t.bigint "message_id"
    t.bigint "conversation_id"
    t.bigint "contact_id"
    t.bigint "inbox_id"
    t.string "ctwa_clid", limit: 255
    t.datetime "clicked_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "clicked_at"], name: "index_crm_ad_clicks_on_account_id_and_clicked_at"
    t.index ["ad_id", "clicked_at"], name: "index_crm_ad_clicks_on_ad_id_and_clicked_at"
    t.index ["contact_id"], name: "index_crm_ad_clicks_on_contact_id"
    t.index ["conversation_id"], name: "index_crm_ad_clicks_on_conversation_id"
    t.index ["message_id"], name: "index_crm_ad_clicks_on_message_id", unique: true
  end

  create_table "crm_ad_link_clicks", force: :cascade do |t|
    t.bigint "ad_link_id", null: false
    t.string "code", limit: 8, null: false
    t.string "campaign_id", limit: 20
    t.string "ad_group_id", limit: 20
    t.string "creative_id", limit: 20
    t.string "gclid", limit: 255
    t.string "gbraid", limit: 255
    t.string "wbraid", limit: 255
    t.datetime "created_at", null: false
    t.index ["ad_link_id"], name: "index_crm_ad_link_clicks_on_ad_link_id"
    t.index ["code"], name: "index_crm_ad_link_clicks_on_code", unique: true
    t.index ["created_at"], name: "index_crm_ad_link_clicks_on_created_at"
  end

  create_table "crm_ad_links", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "slug", limit: 16, null: false
    t.string "name", limit: 100, null: false
    t.string "title", limit: 100, null: false
    t.text "description"
    t.text "message", null: false
    t.integer "clicks_count", default: 0, null: false
    t.integer "conversations_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_ad_links_on_account_id"
    t.index ["inbox_id"], name: "index_crm_ad_links_on_inbox_id"
    t.index ["slug"], name: "index_crm_ad_links_on_slug", unique: true
  end

  create_table "crm_ad_spends", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "ad_account_id", null: false
    t.string "platform", limit: 20, null: false
    t.date "date", null: false
    t.string "external_campaign_id", limit: 64
    t.string "campaign_name", limit: 255
    t.string "external_adset_id", limit: 64
    t.string "adset_name", limit: 255
    t.string "external_ad_id", limit: 64, null: false
    t.string "ad_name", limit: 255
    t.decimal "spend", precision: 15, scale: 4, default: "0.0", null: false
    t.bigint "impressions", default: 0, null: false
    t.bigint "clicks", default: 0, null: false
    t.string "currency", limit: 3, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "date"], name: "index_crm_ad_spends_on_account_id_and_date"
    t.index ["ad_account_id", "external_ad_id", "date"], name: "index_crm_ad_spends_on_ad_account_ad_and_date", unique: true
  end

  create_table "crm_ads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "source_id", limit: 255, null: false
    t.string "source_type", limit: 20
    t.string "platform", limit: 20
    t.string "headline", limit: 255
    t.text "body"
    t.text "source_url"
    t.string "media_type", limit: 20
    t.text "image_url"
    t.text "thumbnail_url"
    t.integer "clicks_count", default: 0, null: false
    t.datetime "first_seen_at", null: false
    t.datetime "last_seen_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "external_campaign_id", limit: 64
    t.index ["account_id", "last_seen_at"], name: "index_crm_ads_on_account_id_and_last_seen_at"
    t.index ["account_id", "source_id"], name: "index_crm_ads_on_account_id_and_source_id", unique: true
  end

  create_table "crm_ai_action_approvals", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "crm_ai_agent_id"
    t.bigint "conversation_id", null: false
    t.bigint "crm_ai_tool_id", null: false
    t.string "mcp_tool_name", limit: 128
    t.string "label", limit: 200, null: false
    t.jsonb "arguments", default: {}, null: false
    t.string "status", limit: 10, default: "pending", null: false
    t.bigint "decided_by_id"
    t.datetime "decided_at"
    t.integer "http_status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status", "created_at"], name: "idx_on_account_id_status_created_at_67353a252f"
    t.index ["conversation_id"], name: "index_crm_ai_action_approvals_on_conversation_id"
    t.index ["crm_ai_agent_id"], name: "index_crm_ai_action_approvals_on_crm_ai_agent_id"
    t.index ["crm_ai_tool_id"], name: "index_crm_ai_action_approvals_on_crm_ai_tool_id"
    t.index ["decided_by_id"], name: "index_crm_ai_action_approvals_on_decided_by_id"
  end

  create_table "crm_ai_action_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id"
    t.bigint "crm_ai_agent_id"
    t.string "action", limit: 30, null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "created_at"], name: "index_crm_ai_action_events_on_account_id_and_created_at"
  end

  create_table "crm_ai_agent_inboxes", force: :cascade do |t|
    t.bigint "crm_ai_agent_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["crm_ai_agent_id", "inbox_id"], name: "index_crm_ai_agent_inboxes_on_agent_and_inbox", unique: true
    t.index ["crm_ai_agent_id"], name: "index_crm_ai_agent_inboxes_on_crm_ai_agent_id"
    t.index ["inbox_id"], name: "index_crm_ai_agent_inboxes_on_inbox_id"
  end

  create_table "crm_ai_agent_routes", force: :cascade do |t|
    t.bigint "crm_ai_agent_id", null: false
    t.bigint "target_agent_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["crm_ai_agent_id", "target_agent_id"], name: "index_crm_ai_agent_routes_on_agent_and_target", unique: true
    t.index ["crm_ai_agent_id"], name: "index_crm_ai_agent_routes_on_crm_ai_agent_id"
    t.index ["target_agent_id"], name: "index_crm_ai_agent_routes_on_target_agent_id"
  end

  create_table "crm_ai_agent_versions", force: :cascade do |t|
    t.bigint "crm_ai_agent_id", null: false
    t.bigint "user_id"
    t.integer "number", null: false
    t.string "source", limit: 20, null: false
    t.jsonb "config", default: {}, null: false
    t.datetime "created_at", null: false
    t.bigint "mcp_access_id"
    t.index ["crm_ai_agent_id", "number"], name: "index_crm_ai_agent_versions_on_crm_ai_agent_id_and_number", unique: true
    t.index ["user_id"], name: "index_crm_ai_agent_versions_on_user_id"
  end

  create_table "crm_ai_agents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 80, null: false
    t.boolean "enabled", default: true, null: false
    t.text "instructions"
    t.text "knowledge"
    t.jsonb "capabilities", default: ["handoff"], null: false
    t.bigint "handoff_team_id"
    t.bigint "handoff_assignee_id"
    t.text "handoff_message"
    t.integer "max_replies_per_conversation", default: 20, null: false
    t.bigint "agent_bot_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "role", limit: 20, default: "specialist", null: false
    t.text "routing_description"
    t.string "model", limit: 120
    t.string "provider", limit: 20
    t.jsonb "draft"
    t.datetime "draft_saved_at"
    t.integer "draft_base_version"
    t.integer "published_version"
    t.bigint "draft_saved_by_id"
    t.string "knowledge_scope", limit: 20, default: "all", null: false
    t.bigint "knowledge_item_ids", default: [], null: false, array: true
    t.bigint "knowledge_file_ids", default: [], null: false, array: true
    t.bigint "draft_mcp_access_id"
    t.boolean "hear_audio", default: false, null: false
    t.boolean "see_images", default: false, null: false
    t.boolean "read_pdfs", default: false, null: false
    t.boolean "see_videos", default: false, null: false
    t.jsonb "schedule"
    t.boolean "closed_on_holidays", default: false, null: false
    t.text "out_of_hours_message"
    t.jsonb "filters", default: {}, null: false
    t.jsonb "tool_choices", default: [], null: false
    t.string "web_search", limit: 10, default: "account", null: false
    t.string "web_search_provider", limit: 20
    t.string "voice_reply", limit: 20, default: "off", null: false
    t.string "voice_provider", limit: 20
    t.string "voice_id", limit: 120
    t.decimal "voice_speed", precision: 3, scale: 2
    t.string "media_creation", limit: 20, default: "off", null: false
    t.string "image_model", limit: 120
    t.string "video_model", limit: 120
    t.jsonb "consult_agent_ids", default: [], null: false
    t.string "action_autonomy", limit: 10, default: "ask", null: false
    t.string "store_key", limit: 30
    t.index ["account_id", "store_key"], name: "index_crm_ai_agents_on_account_and_store_key", unique: true, where: "(store_key IS NOT NULL)"
    t.index ["account_id"], name: "index_crm_ai_agents_on_account_id"
  end

  create_table "crm_ai_audit_criteria", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 80, null: false
    t.string "description", limit: 300
    t.integer "weight", default: 1, null: false
    t.string "scale", limit: 10, default: "score", null: false
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "position"], name: "index_crm_ai_audit_criteria_on_account_position"
  end

  create_table "crm_ai_audit_reviews", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.date "report_date", null: false
    t.string "subject_type", limit: 40, null: false
    t.bigint "subject_id", null: false
    t.bigint "conversation_id"
    t.bigint "agent_id"
    t.bigint "crm_ai_agent_id"
    t.string "handled_by", limit: 10, null: false
    t.string "channel", limit: 15, null: false
    t.string "status", limit: 20, null: false
    t.decimal "score", precision: 4, scale: 1
    t.jsonb "scores", default: {}, null: false
    t.jsonb "call_data", default: {}, null: false
    t.string "summary", limit: 500
    t.string "improvement", limit: 500
    t.string "excerpt", limit: 300
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "reaudit_requested_at"
    t.date "since"
    t.index ["account_id", "agent_id", "report_date"], name: "index_crm_ai_audit_reviews_on_agent_day"
    t.index ["account_id", "report_date", "subject_type", "subject_id"], name: "index_crm_ai_audit_reviews_on_subject_day", unique: true
    t.index ["conversation_id"], name: "index_crm_ai_audit_reviews_on_conversation_id"
  end

  create_table "crm_ai_audit_settings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.boolean "enabled", default: false, null: false
    t.bigint "inbox_ids", default: [], null: false, array: true
    t.string "audience", limit: 10, default: "both", null: false
    t.string "run_at", limit: 5, default: "23:00", null: false
    t.integer "daily_limit"
    t.boolean "include_calls", default: true, null: false
    t.boolean "share_with_agents", default: false, null: false
    t.date "last_run_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "conversation_statuses", default: ["resolved", "snoozed"], null: false, array: true
    t.index ["account_id"], name: "index_crm_ai_audit_settings_on_account_id", unique: true
  end

  create_table "crm_ai_audit_waits", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.date "since", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_ai_audit_waits_on_account_id"
    t.index ["conversation_id"], name: "index_crm_ai_audit_waits_on_conversation_id", unique: true
  end

  create_table "crm_ai_background_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "kind", limit: 40, null: false
    t.string "status", limit: 20, default: "running", null: false
    t.datetime "started_at", null: false
    t.datetime "finished_at"
    t.integer "items_processed", default: 0, null: false
    t.integer "items_created", default: 0, null: false
    t.integer "calls", default: 0, null: false
    t.integer "failed_calls", default: 0, null: false
    t.integer "input_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.decimal "cost_cents", precision: 14, scale: 6, default: "0.0", null: false
    t.string "error_code", limit: 60
    t.string "skip_reason", limit: 60
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "kind", "started_at"], name: "index_crm_ai_background_runs_on_account_kind_started"
    t.index ["account_id", "started_at"], name: "index_crm_ai_background_runs_on_account_started"
  end

  create_table "crm_ai_budget_alerts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "acknowledged_by_id"
    t.date "month", null: false
    t.integer "percent", null: false
    t.integer "budget_cents", null: false
    t.decimal "spent_cents", precision: 14, scale: 6, null: false
    t.datetime "acknowledged_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "month", "budget_cents", "percent"], name: "index_crm_ai_budget_alerts_once", unique: true
  end

  create_table "crm_ai_conversation_agents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "crm_ai_agent_id", null: false
    t.bigint "routed_from_agent_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "passed_on_purpose", default: false, null: false
    t.bigint "crm_ai_router_intent_id"
    t.index ["conversation_id"], name: "index_crm_ai_conversation_agents_on_conversation_id", unique: true
    t.index ["crm_ai_agent_id"], name: "index_crm_ai_conversation_agents_on_crm_ai_agent_id"
    t.index ["crm_ai_router_intent_id"], name: "index_crm_ai_conversation_agents_on_crm_ai_router_intent_id"
  end

  create_table "crm_ai_conversation_analyses", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.string "situation", limit: 20
    t.string "reason", limit: 300
    t.string "next_step", limit: 400
    t.datetime "analyzed_at"
    t.bigint "last_message_id"
    t.string "model", limit: 120
    t.bigint "analyzed_by_id"
    t.string "error_code", limit: 60
    t.bigint "queued_run_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "settled_at"
    t.bigint "settled_by_id"
    t.index ["account_id", "situation"], name: "index_crm_ai_conversation_analyses_on_situation"
    t.index ["conversation_id"], name: "index_crm_ai_conversation_analyses_on_conversation_id", unique: true
    t.index ["queued_run_id"], name: "index_crm_ai_conversation_analyses_on_queued_run", where: "(queued_run_id IS NOT NULL)"
  end

  create_table "crm_ai_deliveries", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "agent_id"
    t.bigint "user_id"
    t.bigint "routine_id"
    t.string "agent_name", default: "", null: false
    t.string "title", limit: 160, null: false
    t.text "request", null: false
    t.text "content", default: "", null: false
    t.string "status", limit: 20, default: "queued", null: false
    t.string "error_code", limit: 60
    t.decimal "cost_cents", precision: 14, scale: 6, default: "0.0", null: false
    t.boolean "automatic", default: false, null: false
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_crm_ai_deliveries_on_account_id_and_created_at"
    t.index ["agent_id"], name: "index_crm_ai_deliveries_on_agent_id"
    t.index ["routine_id"], name: "index_crm_ai_deliveries_on_routine_id"
    t.index ["status", "updated_at"], name: "index_crm_ai_deliveries_on_status_and_updated_at"
  end

  create_table "crm_ai_evaluation_coachings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.jsonb "suggestions", default: [], null: false
    t.datetime "requested_at"
    t.datetime "generated_at"
    t.bigint "last_review_id"
    t.integer "ratings_count", default: 0, null: false
    t.string "error_code"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id"], name: "index_crm_ai_evaluation_coachings_on_account_id_and_user_id", unique: true
    t.index ["account_id"], name: "index_crm_ai_evaluation_coachings_on_account_id"
    t.index ["user_id"], name: "index_crm_ai_evaluation_coachings_on_user_id"
  end

  create_table "crm_ai_handoffs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "crm_ai_agent_id"
    t.string "reason", limit: 30, null: false
    t.string "status", limit: 20, default: "open", null: false
    t.text "summary"
    t.bigint "acknowledged_by_id"
    t.datetime "acknowledged_at"
    t.bigint "released_by_id"
    t.datetime "released_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "pending_question", limit: 160
    t.index ["account_id", "status", "created_at"], name: "index_crm_ai_handoffs_on_account_id_and_status_and_created_at"
    t.index ["conversation_id"], name: "index_crm_ai_handoffs_on_conversation_id"
    t.index ["crm_ai_agent_id"], name: "index_crm_ai_handoffs_on_crm_ai_agent_id"
  end

  create_table "crm_ai_learning_reads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "read_at", null: false
    t.bigint "last_message_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "read_at"], name: "index_crm_ai_learning_reads_on_account_read_at"
    t.index ["conversation_id"], name: "index_crm_ai_learning_reads_on_conversation_id", unique: true
  end

  create_table "crm_ai_mcp_accesses", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "created_by_id"
    t.string "name", limit: 60, null: false
    t.string "token_digest", limit: 64, null: false
    t.string "token_hint", limit: 4, null: false
    t.boolean "can_save_drafts", default: true, null: false
    t.boolean "can_write_articles", default: true, null: false
    t.boolean "can_test", default: false, null: false
    t.boolean "can_publish", default: false, null: false
    t.datetime "last_used_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_ai_mcp_accesses_on_account_id"
    t.index ["created_by_id"], name: "index_crm_ai_mcp_accesses_on_created_by_id"
    t.index ["token_digest"], name: "index_crm_ai_mcp_accesses_on_token_digest", unique: true
  end

  create_table "crm_ai_provider_keys", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "provider", limit: 20, null: false
    t.text "api_key", null: false
    t.string "api_key_hint", limit: 8
    t.datetime "api_key_updated_at"
    t.string "api_base_url", limit: 2048
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name", limit: 60
    t.string "last_error_code", limit: 30
    t.datetime "last_error_at"
    t.index ["account_id", "provider"], name: "index_crm_ai_provider_keys_on_account_id_and_provider"
  end

  create_table "crm_ai_router_inboxes", force: :cascade do |t|
    t.bigint "crm_ai_router_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["crm_ai_router_id"], name: "index_crm_ai_router_inboxes_on_crm_ai_router_id"
    t.index ["inbox_id"], name: "index_crm_ai_router_inboxes_on_inbox_id", unique: true
  end

  create_table "crm_ai_router_intents", force: :cascade do |t|
    t.bigint "crm_ai_router_id", null: false
    t.bigint "crm_ai_agent_id", null: false
    t.string "name", limit: 80, null: false
    t.text "description", null: false
    t.jsonb "examples", default: [], null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "crm_funnel_stage_id"
    t.index ["crm_ai_agent_id"], name: "index_crm_ai_router_intents_on_crm_ai_agent_id"
    t.index ["crm_ai_router_id"], name: "index_crm_ai_router_intents_on_crm_ai_router_id"
    t.index ["crm_funnel_stage_id"], name: "index_crm_ai_router_intents_on_crm_funnel_stage_id"
  end

  create_table "crm_ai_routers", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 80, null: false
    t.boolean "enabled", default: false, null: false
    t.string "provider", limit: 20
    t.string "model", limit: 120
    t.integer "min_confidence", default: 60, null: false
    t.integer "context_messages", default: 8, null: false
    t.bigint "fallback_agent_id"
    t.text "switch_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_ai_routers_on_account_id"
    t.index ["fallback_agent_id"], name: "index_crm_ai_routers_on_fallback_agent_id"
  end

  create_table "crm_ai_routines", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "agent_id"
    t.bigint "user_id"
    t.bigint "thread_id"
    t.string "title", limit: 120, null: false
    t.text "request", null: false
    t.string "frequency", limit: 10, default: "weekly", null: false
    t.integer "weekday", default: 1, null: false
    t.integer "month_day", default: 1, null: false
    t.integer "hour", default: 8, null: false
    t.boolean "enabled", default: false, null: false
    t.date "last_run_on"
    t.string "last_error", limit: 60
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_ai_routines_on_account_id"
    t.index ["agent_id"], name: "index_crm_ai_routines_on_agent_id"
  end

  create_table "crm_ai_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "crm_ai_agent_id"
    t.string "kind", limit: 20, null: false
    t.bigint "source_id", null: false
    t.string "outcome", limit: 20, default: "running", null: false
    t.string "problem", limit: 60
    t.jsonb "steps", default: [], null: false
    t.integer "input_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.decimal "cost_cents", precision: 14, scale: 6, default: "0.0", null: false
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "cost_currency", limit: 3, default: "BRL", null: false
    t.index ["account_id", "created_at"], name: "index_crm_ai_runs_on_account_id_and_created_at"
    t.index ["conversation_id"], name: "index_crm_ai_runs_on_conversation_id"
    t.index ["crm_ai_agent_id"], name: "index_crm_ai_runs_on_crm_ai_agent_id"
  end

  create_table "crm_ai_settings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.boolean "enabled", default: true, null: false
    t.integer "monthly_budget_cents"
    t.string "provider", limit: 20
    t.string "model", limit: 120
    t.integer "alert_threshold_percent", default: 80, null: false
    t.datetime "threshold_alerted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "self_learning_enabled", default: false, null: false
    t.datetime "self_learning_checked_until"
    t.text "api_key"
    t.string "api_key_hint", limit: 8
    t.datetime "api_key_updated_at"
    t.string "api_base_url", limit: 2048
    t.text "openrouter_api_key"
    t.string "openrouter_api_key_hint", limit: 8
    t.datetime "openrouter_api_key_updated_at"
    t.string "agentless_provider", limit: 20
    t.string "agentless_model", limit: 120
    t.string "budget_currency", limit: 3, default: "BRL", null: false
    t.string "default_agent_provider", limit: 20
    t.string "default_agent_model", limit: 120
    t.string "agent_language", limit: 10
    t.string "agent_tone", limit: 20
    t.boolean "web_search_allowed", default: true, null: false
    t.boolean "web_search_default", default: false, null: false
    t.integer "web_search_max_per_conversation", default: 5, null: false
    t.string "web_search_provider", limit: 20
    t.string "web_search_fallback_provider", limit: 20
    t.string "self_learning_schedule", limit: 20, default: "daily", null: false
    t.integer "self_learning_daily_limit"
    t.integer "self_learning_confirm_cents", default: 100, null: false
    t.jsonb "ai_chain", default: [], null: false
    t.boolean "contact_memory_enabled", default: true, null: false
    t.index ["account_id"], name: "index_crm_ai_settings_on_account_id", unique: true
  end

  create_table "crm_ai_team_activities", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "agent_kind", limit: 20, null: false
    t.string "kind", limit: 20, null: false
    t.string "status", limit: 20, null: false
    t.string "action", limit: 40
    t.string "summary", limit: 500, default: "", null: false
    t.jsonb "payload", default: {}, null: false
    t.jsonb "result", default: {}, null: false
    t.bigint "user_id"
    t.bigint "decided_by_id"
    t.datetime "decided_at"
    t.bigint "thread_id"
    t.bigint "conversation_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "agent_kind", "created_at"], name: "index_crm_ai_team_activities_on_agent_and_date"
    t.index ["account_id", "created_at"], name: "index_crm_ai_team_activities_on_account_id_and_created_at"
    t.index ["account_id", "status", "created_at"], name: "idx_on_account_id_status_created_at_28b8cb3e65"
  end

  create_table "crm_ai_team_agents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "kind", limit: 20, null: false
    t.boolean "enabled", default: true, null: false
    t.string "autonomy", limit: 20, default: "suggest", null: false
    t.integer "daily_limit", default: 20, null: false
    t.integer "monthly_limit", default: 300, null: false
    t.boolean "business_hours_only", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "custom_instructions", default: "", null: false
    t.index ["account_id", "kind"], name: "index_crm_ai_team_agents_on_account_id_and_kind", unique: true
  end

  create_table "crm_ai_team_messages", force: :cascade do |t|
    t.bigint "thread_id", null: false
    t.bigint "account_id", null: false
    t.string "role", limit: 12, null: false
    t.string "agent_kind", limit: 20
    t.text "content", default: "", null: false
    t.jsonb "actions", default: [], null: false
    t.string "status", limit: 20, default: "ok", null: false
    t.string "error_code", limit: 60
    t.bigint "conversation_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["thread_id", "id"], name: "index_crm_ai_team_messages_on_thread_id_and_id"
  end

  create_table "crm_ai_team_schedules", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "thread_id"
    t.string "agent_kind", limit: 20, null: false
    t.string "prompt", limit: 500, null: false
    t.integer "hour", default: 8, null: false
    t.boolean "enabled", default: true, null: false
    t.date "last_run_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id"], name: "index_crm_ai_team_schedules_on_account_id_and_user_id"
    t.index ["enabled", "hour"], name: "index_crm_ai_team_schedules_on_enabled_and_hour"
  end

  create_table "crm_ai_team_threads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.string "title", limit: 120
    t.datetime "last_message_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id", "last_message_at"], name: "index_crm_ai_team_threads_on_owner_and_last"
  end

  create_table "crm_ai_tools", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "kind", limit: 10, default: "http", null: false
    t.string "name", limit: 80, null: false
    t.text "description", null: false
    t.boolean "enabled", default: true, null: false
    t.string "http_method", limit: 10, default: "GET", null: false
    t.string "url", limit: 2048, null: false
    t.string "auth_type", limit: 10, default: "none", null: false
    t.string "auth_header_name", limit: 80
    t.text "secret"
    t.string "secret_hint", limit: 4
    t.jsonb "parameters", default: [], null: false
    t.text "body_template"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "mcp_tools", default: [], null: false
    t.index ["account_id"], name: "index_crm_ai_tools_on_account_id"
  end

  create_table "crm_ai_usages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "feature", limit: 40, null: false
    t.string "source_type", limit: 60
    t.bigint "source_id"
    t.bigint "conversation_id"
    t.string "provider", limit: 20
    t.string "model", limit: 120
    t.integer "input_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.decimal "cost_cents", precision: 14, scale: 6, default: "0.0", null: false
    t.string "status", limit: 20, null: false
    t.string "error_code", limit: 60
    t.integer "latency_ms"
    t.datetime "created_at", null: false
    t.string "cost_currency", limit: 3, default: "BRL", null: false
    t.bigint "background_run_id"
    t.index ["account_id", "created_at"], name: "index_crm_ai_usages_on_account_id_and_created_at"
    t.index ["account_id", "feature", "created_at"], name: "index_crm_ai_usages_on_account_id_and_feature_and_created_at"
    t.index ["background_run_id"], name: "index_crm_ai_usages_on_background_run_id", where: "(background_run_id IS NOT NULL)"
    t.index ["source_type", "source_id"], name: "index_crm_ai_usages_on_source_type_and_source_id"
  end

  create_table "crm_ai_voice_keys", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "provider", limit: 20, null: false
    t.text "api_key", null: false
    t.string "api_key_hint", limit: 8
    t.datetime "api_key_updated_at"
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name", limit: 60
    t.string "last_error_code", limit: 30
    t.datetime "last_error_at"
    t.index ["account_id", "provider"], name: "index_crm_ai_voice_keys_on_account_id_and_provider"
    t.index ["account_id", "provider"], name: "index_crm_ai_voice_keys_one_per_voice_service", unique: true, where: "((provider)::text <> 'openrouter'::text)"
  end

  create_table "crm_ai_web_search_keys", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "provider", limit: 20, null: false
    t.text "api_key", null: false
    t.string "api_key_hint", limit: 8
    t.datetime "api_key_updated_at"
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "monthly_limit"
    t.index ["account_id", "provider"], name: "index_crm_ai_web_search_keys_on_account_id_and_provider", unique: true
  end

  create_table "crm_campaign_recipients", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "campaign_id", null: false
    t.bigint "crm_task_id"
    t.bigint "conversation_id", null: false
    t.bigint "contact_id"
    t.string "status", limit: 20, default: "pending", null: false
    t.string "error_code", limit: 60
    t.bigint "crm_followup_run_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id", "conversation_id"], name: "index_crm_campaign_recipients_on_campaign_and_conversation", unique: true
    t.index ["campaign_id", "status"], name: "index_crm_campaign_recipients_on_campaign_and_status"
    t.index ["contact_id"], name: "index_crm_campaign_recipients_on_contact_id"
    t.index ["conversation_id"], name: "index_crm_campaign_recipients_on_conversation_id"
    t.index ["crm_followup_run_id"], name: "index_crm_campaign_recipients_on_crm_followup_run_id"
    t.index ["crm_task_id"], name: "index_crm_campaign_recipients_on_crm_task_id"
  end

  create_table "crm_campaigns", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 120, null: false
    t.string "kind", limit: 20, null: false
    t.text "content"
    t.bigint "followup_flow_id"
    t.jsonb "audience", default: {}, null: false
    t.string "status", limit: 20, default: "draft", null: false
    t.integer "recipients_count", default: 0, null: false
    t.bigint "created_by_id"
    t.bigint "started_by_id"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, lower((name)::text)", name: "index_crm_campaigns_on_account_and_lower_name", unique: true
    t.index ["account_id", "status", "created_at"], name: "index_crm_campaigns_on_account_status_created"
    t.index ["followup_flow_id"], name: "index_crm_campaigns_on_followup_flow_id"
  end

  create_table "crm_chatbot_inboxes", force: :cascade do |t|
    t.bigint "chatbot_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chatbot_id", "inbox_id"], name: "index_crm_chatbot_inboxes_on_chatbot_id_and_inbox_id", unique: true
    t.index ["inbox_id"], name: "index_crm_chatbot_inboxes_on_inbox_id"
  end

  create_table "crm_chatbot_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "chatbot_id", null: false
    t.bigint "version_id"
    t.bigint "conversation_id", null: false
    t.integer "status", default: 0, null: false
    t.string "end_reason", limit: 60
    t.jsonb "state", default: {}, null: false
    t.bigint "last_message_id"
    t.datetime "wake_at"
    t.datetime "ended_at"
    t.boolean "ai_in_charge", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_chatbot_runs_on_account_id"
    t.index ["chatbot_id", "created_at"], name: "index_crm_chatbot_runs_on_chatbot_id_and_created_at"
    t.index ["conversation_id", "created_at"], name: "index_crm_chatbot_runs_on_conversation_id_and_created_at"
    t.index ["conversation_id"], name: "index_crm_chatbot_runs_one_active_per_conversation", unique: true, where: "(status = 0)"
    t.index ["status", "wake_at"], name: "index_crm_chatbot_runs_on_status_and_wake_at"
    t.index ["version_id"], name: "index_crm_chatbot_runs_on_version_id"
  end

  create_table "crm_chatbot_versions", force: :cascade do |t|
    t.bigint "chatbot_id", null: false
    t.integer "number", null: false
    t.jsonb "flow", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.index ["chatbot_id", "number"], name: "index_crm_chatbot_versions_on_chatbot_id_and_number", unique: true
  end

  create_table "crm_chatbots", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 80, null: false
    t.string "description", limit: 300
    t.boolean "enabled", default: true, null: false
    t.jsonb "draft"
    t.datetime "draft_saved_at"
    t.bigint "draft_saved_by_id"
    t.bigint "published_version_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, lower((name)::text)", name: "index_crm_chatbots_on_account_and_lower_name", unique: true
  end

  create_table "crm_company_memories", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.text "content", null: false
    t.boolean "active", default: true, null: false
    t.date "valid_until"
    t.string "source", limit: 20, default: "manual", null: false
    t.bigint "created_by_id"
    t.bigint "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "subject", limit: 20
    t.index ["account_id", "created_at"], name: "index_crm_company_memories_on_account_created"
  end

  create_table "crm_contact_ai_blocks", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "contact_id"], name: "index_crm_contact_ai_blocks_on_account_id_and_contact_id", unique: true
    t.index ["contact_id"], name: "index_crm_contact_ai_blocks_on_contact_id"
    t.index ["created_by_id"], name: "index_crm_contact_ai_blocks_on_created_by_id"
  end

  create_table "crm_contact_memories", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.text "content", null: false
    t.string "source", limit: 20, default: "manual", null: false
    t.bigint "created_by_id"
    t.bigint "source_conversation_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kind", limit: 20
    t.index ["account_id", "contact_id", "created_at"], name: "index_crm_contact_memories_on_account_contact_created"
  end

  create_table "crm_contact_memory_reads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "last_message_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_contact_memory_reads_on_account_id"
    t.index ["conversation_id"], name: "index_crm_contact_memory_reads_on_conversation_id", unique: true
  end

  create_table "crm_contact_opt_outs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.string "reason", limit: 20, null: false
    t.string "keyword", limit: 60
    t.bigint "source_message_id"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "contact_id"], name: "index_crm_contact_opt_outs_on_account_id_and_contact_id", unique: true
    t.index ["contact_id"], name: "index_crm_contact_opt_outs_on_contact_id"
  end

  create_table "crm_contact_owners", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "user_id", null: false
    t.bigint "assigned_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id"], name: "index_crm_contact_owners_on_account_and_user"
    t.index ["contact_id"], name: "index_crm_contact_owners_on_contact_id", unique: true
  end

  create_table "crm_conversion_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id"
    t.bigint "contact_id"
    t.bigint "conversation_id"
    t.bigint "task_id"
    t.bigint "rule_id"
    t.bigint "ad_click_id"
    t.bigint "ad_id"
    t.string "meta_event", limit: 40, null: false
    t.string "event_id", limit: 120, null: false
    t.datetime "event_time", null: false
    t.string "ctwa_clid", limit: 255
    t.decimal "value", precision: 12, scale: 2
    t.string "currency", limit: 3
    t.string "match_type", limit: 20, default: "ctwa_clid", null: false
    t.boolean "test", default: false, null: false
    t.string "status", limit: 20, default: "pending", null: false
    t.string "skip_reason", limit: 40
    t.boolean "retryable", default: false, null: false
    t.integer "attempts", default: 0, null: false
    t.integer "http_status"
    t.integer "error_code"
    t.integer "error_subcode"
    t.string "error_message", limit: 255
    t.string "fbtrace_id", limit: 64
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_crm_conversion_events_on_account_id_and_created_at"
    t.index ["account_id", "event_id"], name: "index_crm_conversion_events_on_account_id_and_event_id", unique: true
    t.index ["contact_id"], name: "index_crm_conversion_events_on_contact_id"
    t.index ["status", "updated_at"], name: "index_crm_conversion_events_on_status_and_updated_at"
    t.index ["task_id"], name: "index_crm_conversion_events_on_task_id"
  end

  create_table "crm_followup_flows", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 120, null: false
    t.text "description"
    t.boolean "active", default: false, null: false
    t.datetime "activated_at"
    t.string "trigger_type", limit: 40, null: false
    t.jsonb "trigger_config", default: {}, null: false
    t.jsonb "steps", default: [], null: false
    t.boolean "stop_on_reply", default: true, null: false
    t.bigint "created_by_id"
    t.integer "runs_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, lower((name)::text)", name: "index_crm_followup_flows_on_account_and_lower_name", unique: true
    t.index ["account_id", "active", "trigger_type"], name: "index_crm_followup_flows_on_account_active_trigger"
  end

  create_table "crm_followup_run_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "run_id", null: false
    t.string "step_id", limit: 40
    t.string "kind", limit: 40, null: false
    t.jsonb "detail", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["run_id", "created_at"], name: "index_crm_followup_run_events_on_run_id_and_created_at"
  end

  create_table "crm_followup_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "flow_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "contact_id"
    t.integer "status", default: 0, null: false
    t.jsonb "cursor", default: {}, null: false
    t.datetime "wake_at"
    t.jsonb "repeat_counts", default: {}, null: false
    t.jsonb "state", default: {}, null: false
    t.bigint "started_by_id"
    t.string "start_reason", limit: 40
    t.string "end_reason", limit: 60
    t.datetime "ended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "paused_at"
    t.index ["account_id", "ended_at"], name: "index_crm_followup_runs_on_account_id_and_ended_at"
    t.index ["account_id", "status"], name: "index_crm_followup_runs_on_account_id_and_status"
    t.index ["conversation_id", "status"], name: "index_crm_followup_runs_on_conversation_id_and_status"
    t.index ["flow_id", "conversation_id"], name: "index_crm_followup_runs_one_active_per_flow_and_conversation", unique: true, where: "(status = ANY (ARRAY[0, 1]))"
    t.index ["flow_id", "created_at"], name: "index_crm_followup_runs_on_flow_id_and_created_at"
    t.index ["status", "wake_at"], name: "index_crm_followup_runs_on_status_and_wake_at"
  end

  create_table "crm_funnel_inboxes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "funnel_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_funnel_inboxes_on_account_id"
    t.index ["funnel_id", "inbox_id"], name: "index_crm_funnel_inboxes_on_funnel_id_and_inbox_id", unique: true
    t.index ["inbox_id"], name: "index_crm_funnel_inboxes_on_inbox_id"
  end

  create_table "crm_funnel_members", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "funnel_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_funnel_members_on_account_id"
    t.index ["funnel_id", "user_id"], name: "index_crm_funnel_members_on_funnel_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_crm_funnel_members_on_user_id"
  end

  create_table "crm_funnel_stages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "funnel_id", null: false
    t.string "name", limit: 80, null: false
    t.string "color", limit: 7, default: "#64748B", null: false
    t.integer "position", default: 0, null: false
    t.integer "kind", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "meaning", limit: 40
    t.text "ai_description"
    t.index ["account_id"], name: "index_crm_funnel_stages_on_account_id"
    t.index ["funnel_id", "position"], name: "index_crm_funnel_stages_on_funnel_id_and_position"
    t.index ["funnel_id"], name: "index_crm_funnel_stages_one_lost_per_funnel", unique: true, where: "(kind = 2)"
    t.index ["funnel_id"], name: "index_crm_funnel_stages_one_won_per_funnel", unique: true, where: "(kind = 1)"
  end

  create_table "crm_funnels", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 120, null: false
    t.text "description"
    t.string "template", limit: 40
    t.boolean "auto_create_tasks", default: false, null: false
    t.boolean "auto_assign_task", default: false, null: false
    t.boolean "auto_assign_conversation", default: false, null: false
    t.boolean "resolve_conversation_on_task_done", default: false, null: false
    t.boolean "win_task_on_conversation_resolved", default: false, null: false
    t.bigint "last_assigned_user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "event_routes", default: {}, null: false
    t.index "account_id, lower((name)::text)", name: "index_crm_funnels_on_account_id_and_lower_name", unique: true
  end

  create_table "crm_goals", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "funnel_id"
    t.bigint "user_id"
    t.bigint "created_by_id"
    t.string "metric", limit: 20, null: false
    t.date "period_start", null: false
    t.bigint "target", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, period_start, metric, COALESCE(funnel_id, (0)::bigint), COALESCE(user_id, (0)::bigint)", name: "index_crm_goals_uniqueness", unique: true
    t.index ["funnel_id"], name: "index_crm_goals_on_funnel_id"
    t.index ["user_id"], name: "index_crm_goals_on_user_id"
  end

  create_table "crm_google_connections", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "connected_by_id"
    t.text "refresh_token"
    t.string "token_status", limit: 30, default: "missing", null: false
    t.string "token_error", limit: 255
    t.datetime "token_checked_at"
    t.datetime "connected_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_google_connections_on_account_id", unique: true
  end

  create_table "crm_knowledge_chunks", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "crm_knowledge_file_id", null: false
    t.integer "position", null: false
    t.string "heading", limit: 300
    t.text "content", null: false
    t.tsvector "search"
    t.index ["account_id"], name: "index_crm_knowledge_chunks_on_account_id"
    t.index ["crm_knowledge_file_id", "position"], name: "index_crm_knowledge_chunks_on_file_and_position", unique: true
    t.index ["search"], name: "index_crm_knowledge_chunks_on_search", using: :gin
  end

  create_table "crm_knowledge_files", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 255, null: false
    t.string "kind", limit: 10, null: false
    t.bigint "byte_size", null: false
    t.string "status", limit: 20, default: "reading", null: false
    t.string "failure", limit: 40
    t.boolean "active", default: true, null: false
    t.integer "chars", default: 0, null: false
    t.integer "pages"
    t.integer "image_pages"
    t.integer "read_attempts", default: 0, null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "subject", limit: 20
    t.jsonb "topics_draft"
    t.index ["account_id"], name: "index_crm_knowledge_files_on_account_id"
    t.index ["created_by_id"], name: "index_crm_knowledge_files_on_created_by_id"
    t.index ["read_attempts", "id"], name: "index_crm_knowledge_files_waiting", where: "((status)::text = 'reading'::text)"
  end

  create_table "crm_knowledge_items", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "title", limit: 150, null: false
    t.text "content", null: false
    t.boolean "active", default: true, null: false
    t.string "source", limit: 20, default: "manual", null: false
    t.bigint "created_by_id"
    t.bigint "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "crm_ai_agent_id"
    t.bigint "mcp_access_id"
    t.bigint "replaces_id"
    t.string "subject", limit: 20
    t.string "file_name", limit: 255
    t.index ["account_id", "active", "updated_at"], name: "index_crm_knowledge_items_on_account_active_updated"
    t.index ["crm_ai_agent_id"], name: "index_crm_knowledge_items_on_crm_ai_agent_id"
    t.index ["replaces_id"], name: "index_crm_knowledge_items_on_replaces_id"
  end

  create_table "crm_knowledge_suggestions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "kind", limit: 20, default: "knowledge", null: false
    t.string "title", limit: 150
    t.text "content", null: false
    t.string "status", limit: 20, default: "pending", null: false
    t.bigint "contact_id"
    t.bigint "source_conversation_id"
    t.bigint "knowledge_item_id"
    t.bigint "contact_memory_id"
    t.bigint "reviewed_by_id"
    t.datetime "reviewed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "crm_ai_agent_id"
    t.bigint "company_memory_id"
    t.integer "canned_response_id"
    t.index ["account_id", "status", "created_at"], name: "index_crm_knowledge_suggestions_on_account_status_created"
    t.index ["contact_id"], name: "index_crm_knowledge_suggestions_on_contact_id"
    t.index ["crm_ai_agent_id"], name: "index_crm_knowledge_suggestions_on_crm_ai_agent_id"
  end

  create_table "crm_lead_changes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "user_id"
    t.bigint "task_id"
    t.string "field", limit: 20, null: false
    t.string "from_value", limit: 20
    t.string "to_value", limit: 20
    t.string "reason", limit: 20
    t.string "reason_text", limit: 255
    t.datetime "changed_at", null: false
    t.index ["account_id", "changed_at"], name: "index_crm_lead_changes_on_account_id_and_changed_at"
    t.index ["contact_id"], name: "index_crm_lead_changes_on_contact_id"
    t.index ["task_id"], name: "index_crm_lead_changes_on_task_id"
  end

  create_table "crm_lead_marks", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.boolean "active", default: true, null: false
    t.string "origin", limit: 20, null: false
    t.string "origin_name", limit: 120
    t.bigint "rule_id"
    t.bigint "lead_source_id"
    t.bigint "marked_by_id"
    t.datetime "marked_at", null: false
    t.bigint "unmarked_by_id"
    t.datetime "unmarked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "status", limit: 20, default: "new", null: false
    t.datetime "status_changed_at"
    t.bigint "status_changed_by_id"
    t.bigint "status_task_id"
    t.string "previous_status", limit: 20
    t.string "lost_reason", limit: 20
    t.string "lost_reason_text", limit: 255
    t.string "temperature", limit: 10
    t.datetime "temperature_changed_at"
    t.boolean "temperature_auto", default: false, null: false
    t.datetime "last_contact_message_at"
    t.string "interest", limit: 255
    t.bigint "estimated_value_cents"
    t.string "next_step", limit: 255
    t.datetime "next_step_at"
    t.date "expected_close_on"
    t.index ["account_id", "active", "marked_at"], name: "index_crm_lead_marks_on_account_id_and_active_and_marked_at"
    t.index ["account_id", "next_step_at"], name: "index_crm_lead_marks_on_account_and_next_step"
    t.index ["account_id", "status", "status_changed_at"], name: "index_crm_lead_marks_on_account_status_and_date"
    t.index ["account_id", "unmarked_at"], name: "index_crm_lead_marks_on_account_id_and_unmarked_at"
    t.index ["contact_id"], name: "index_crm_lead_marks_on_contact_id", unique: true
    t.index ["lead_source_id"], name: "index_crm_lead_marks_on_lead_source_id"
    t.index ["rule_id"], name: "index_crm_lead_marks_on_rule_id"
    t.index ["status_task_id"], name: "index_crm_lead_marks_on_status_task_id"
    t.index ["temperature", "temperature_changed_at"], name: "index_crm_lead_marks_on_temperature_and_date"
  end

  create_table "crm_lead_rules", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 120, null: false
    t.boolean "active", default: false, null: false
    t.string "condition_type", limit: 20, null: false
    t.bigint "inbox_id"
    t.bigint "label_id"
    t.bigint "lead_source_id"
    t.string "keyword", limit: 255
    t.bigint "funnel_id"
    t.bigint "stage_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "whatsapp_flow_id"
    t.boolean "any_lead_source", default: false, null: false
    t.bigint "target_inbox_id"
    t.bigint "assignee_id"
    t.index "account_id, lower((name)::text)", name: "index_crm_lead_rules_on_account_id_and_lower_name", unique: true
    t.index ["assignee_id"], name: "index_crm_lead_rules_on_assignee_id"
    t.index ["funnel_id"], name: "index_crm_lead_rules_on_funnel_id"
    t.index ["inbox_id"], name: "index_crm_lead_rules_on_inbox_id"
    t.index ["label_id"], name: "index_crm_lead_rules_on_label_id"
    t.index ["lead_source_id"], name: "index_crm_lead_rules_on_lead_source_id"
    t.index ["stage_id"], name: "index_crm_lead_rules_on_stage_id"
    t.index ["target_inbox_id"], name: "index_crm_lead_rules_on_target_inbox_id"
    t.index ["whatsapp_flow_id"], name: "index_crm_lead_rules_on_whatsapp_flow_id"
  end

  create_table "crm_lead_source_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "lead_source_id", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "payload_excerpt", default: {}, null: false
    t.string "error_code", limit: 60
    t.bigint "contact_id"
    t.bigint "task_id"
    t.string "remote_ip_hash", limit: 64
    t.datetime "created_at", null: false
    t.string "error_fields", default: [], null: false, array: true
    t.index ["account_id"], name: "index_crm_lead_source_events_on_account_id"
    t.index ["created_at"], name: "index_crm_lead_source_events_on_created_at"
    t.index ["lead_source_id", "created_at"], name: "index_crm_lead_source_events_on_lead_source_id_and_created_at"
  end

  create_table "crm_lead_sources", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 120, null: false
    t.bigint "funnel_id"
    t.bigint "stage_id"
    t.bigint "inbox_id"
    t.bigint "default_assignee_id"
    t.string "labels", default: [], null: false, array: true
    t.string "token", null: false
    t.boolean "active", default: false, null: false
    t.jsonb "field_mapping", default: {}, null: false
    t.integer "received_count", default: 0, null: false
    t.datetime "last_received_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "converted_rule_id"
    t.jsonb "form_fields", default: [], null: false
    t.boolean "require_contact_identity", default: true, null: false
    t.index "account_id, lower((name)::text)", name: "index_crm_lead_sources_on_account_id_and_lower_name", unique: true
    t.index ["converted_rule_id"], name: "index_crm_lead_sources_on_converted_rule_id"
    t.index ["funnel_id"], name: "index_crm_lead_sources_on_funnel_id"
    t.index ["inbox_id"], name: "index_crm_lead_sources_on_inbox_id"
    t.index ["stage_id"], name: "index_crm_lead_sources_on_stage_id"
    t.index ["token"], name: "index_crm_lead_sources_on_token", unique: true
  end

  create_table "crm_lead_views", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.string "name", limit: 60, null: false
    t.jsonb "filters", default: {}, null: false
    t.boolean "shared", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "shared"], name: "index_crm_lead_views_on_account_id_and_shared"
    t.index ["account_id", "user_id"], name: "index_crm_lead_views_on_account_id_and_user_id"
  end

  create_table "crm_meta_connections", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.boolean "enabled", default: false, null: false
    t.text "access_token"
    t.string "token_status", limit: 30, default: "missing", null: false
    t.string "token_error", limit: 255
    t.datetime "token_checked_at"
    t.string "test_event_code", limit: 64
    t.boolean "test_mode", default: false, null: false
    t.boolean "ldu_enabled", default: false, null: false
    t.string "currency", limit: 3, default: "BRL", null: false
    t.string "terms_version", limit: 20
    t.datetime "terms_accepted_at"
    t.bigint "terms_accepted_by_id"
    t.datetime "last_test_at"
    t.string "last_test_status", limit: 20
    t.string "last_test_message", limit: 255
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "alert_kind", limit: 30
    t.string "alert_message", limit: 255
    t.datetime "alerted_at"
    t.string "ads_permission", limit: 20, default: "unchecked", null: false
    t.bigint "ads_channel_id"
    t.string "ads_login_permission", limit: 20, default: "unchecked", null: false
    t.index ["account_id"], name: "index_crm_meta_connections_on_account_id", unique: true
    t.index ["ads_channel_id"], name: "index_crm_meta_connections_on_ads_channel_id"
  end

  create_table "crm_meta_datasets", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "dataset_id", limit: 32
    t.string "page_id", limit: 32
    t.boolean "enabled", default: true, null: false
    t.datetime "linked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_meta_datasets_on_account_id"
    t.index ["inbox_id"], name: "index_crm_meta_datasets_on_inbox_id", unique: true
  end

  create_table "crm_outbound_messages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "conversation_id", null: false
    t.string "sender_type"
    t.bigint "sender_id"
    t.text "content", null: false
    t.integer "bubble_index", default: 0, null: false
    t.string "source_type", limit: 30, null: false
    t.bigint "source_id"
    t.integer "status", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "sent_at"
    t.bigint "message_id"
    t.string "error_code", limit: 60
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "payload", default: {}, null: false
    t.index ["account_id"], name: "index_crm_outbound_messages_on_account_id"
    t.index ["conversation_id"], name: "index_crm_outbound_messages_on_conversation_id"
    t.index ["inbox_id", "status", "sent_at"], name: "index_crm_outbound_messages_on_inbox_id_and_status_and_sent_at"
    t.index ["message_id"], name: "index_crm_outbound_messages_on_message_id"
    t.index ["source_type", "source_id"], name: "index_crm_outbound_messages_on_source_type_and_source_id"
    t.index ["status", "scheduled_at"], name: "index_crm_outbound_messages_on_status_and_scheduled_at"
  end

  create_table "crm_send_guards", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.boolean "enabled", default: false, null: false
    t.integer "min_interval_seconds", default: 0, null: false
    t.integer "random_delay_min_seconds", default: 0, null: false
    t.integer "random_delay_max_seconds", default: 0, null: false
    t.string "window_start", limit: 5
    t.string "window_end", limit: 5
    t.integer "window_days", default: [0, 1, 2, 3, 4, 5, 6], null: false, array: true
    t.string "timezone"
    t.integer "hourly_cap"
    t.integer "daily_cap"
    t.integer "max_bubble_chars"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_send_guards_on_account_id"
    t.index ["inbox_id"], name: "index_crm_send_guards_on_inbox_id", unique: true
  end

  create_table "crm_send_settings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "opt_out_keywords", default: ["SAIR", "PARAR", "STOP", "CANCELAR"], null: false, array: true
    t.boolean "opt_out_enabled", default: true, null: false
    t.boolean "paused", default: false, null: false
    t.datetime "paused_at"
    t.bigint "paused_by_id"
    t.string "pause_reason", limit: 255
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_send_settings_on_account_id", unique: true
  end

  create_table "crm_task_stage_changes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "task_id", null: false
    t.bigint "funnel_id", null: false
    t.bigint "from_stage_id"
    t.bigint "to_stage_id", null: false
    t.bigint "user_id"
    t.datetime "changed_at", null: false
    t.index ["account_id", "changed_at"], name: "index_crm_task_stage_changes_on_account_id_and_changed_at"
    t.index ["account_id"], name: "index_crm_task_stage_changes_on_account_id"
    t.index ["funnel_id", "changed_at"], name: "index_crm_task_stage_changes_on_funnel_id_and_changed_at"
    t.index ["task_id", "changed_at"], name: "index_crm_task_stage_changes_on_task_id_and_changed_at"
    t.index ["to_stage_id"], name: "index_crm_task_stage_changes_on_to_stage_id"
  end

  create_table "crm_tasks", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "funnel_id", null: false
    t.bigint "stage_id", null: false
    t.bigint "conversation_id"
    t.bigint "contact_id"
    t.bigint "assignee_id"
    t.bigint "created_by_id"
    t.string "title", limit: 255, null: false
    t.text "description"
    t.integer "priority"
    t.datetime "due_at"
    t.integer "position", default: 0, null: false
    t.datetime "stage_entered_at", null: false
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "value_cents"
    t.string "currency", limit: 3, default: "BRL", null: false
    t.index ["account_id"], name: "index_crm_tasks_on_account_id"
    t.index ["assignee_id"], name: "index_crm_tasks_on_assignee_id"
    t.index ["contact_id"], name: "index_crm_tasks_on_contact_id"
    t.index ["conversation_id"], name: "index_crm_tasks_on_conversation_id"
    t.index ["funnel_id", "conversation_id"], name: "index_crm_tasks_on_funnel_id_and_conversation_id", unique: true, where: "(conversation_id IS NOT NULL)"
    t.index ["funnel_id"], name: "index_crm_tasks_on_funnel_id"
    t.index ["stage_id", "position"], name: "index_crm_tasks_on_stage_id_and_position"
  end

  create_table "csat_survey_responses", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "message_id", null: false
    t.integer "rating", null: false
    t.text "feedback_message"
    t.bigint "contact_id", null: false
    t.bigint "assigned_agent_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "csat_review_notes"
    t.datetime "review_notes_updated_at"
    t.bigint "review_notes_updated_by_id"
    t.index ["account_id"], name: "index_csat_survey_responses_on_account_id"
    t.index ["assigned_agent_id"], name: "index_csat_survey_responses_on_assigned_agent_id"
    t.index ["contact_id"], name: "index_csat_survey_responses_on_contact_id"
    t.index ["conversation_id"], name: "index_csat_survey_responses_on_conversation_id"
    t.index ["message_id"], name: "index_csat_survey_responses_on_message_id", unique: true
    t.index ["review_notes_updated_by_id"], name: "index_csat_survey_responses_on_review_notes_updated_by_id"
  end

  create_table "custom_attribute_definitions", force: :cascade do |t|
    t.string "attribute_display_name"
    t.string "attribute_key"
    t.integer "attribute_display_type", default: 0
    t.integer "default_value"
    t.integer "attribute_model", default: 0
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "attribute_description"
    t.jsonb "attribute_values", default: []
    t.string "regex_pattern"
    t.string "regex_cue"
    t.index ["account_id"], name: "index_custom_attribute_definitions_on_account_id"
    t.index ["attribute_key", "attribute_model", "account_id"], name: "attribute_key_model_index", unique: true
  end

  create_table "custom_filters", force: :cascade do |t|
    t.string "name", null: false
    t.integer "filter_type", default: 0, null: false
    t.jsonb "query", default: "{}", null: false
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_custom_filters_on_account_id"
    t.index ["user_id"], name: "index_custom_filters_on_user_id"
  end

  create_table "custom_roles", force: :cascade do |t|
    t.string "name"
    t.string "description"
    t.bigint "account_id", null: false
    t.text "permissions", default: [], array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_custom_roles_on_account_id"
  end

  create_table "dashboard_apps", force: :cascade do |t|
    t.string "title", null: false
    t.jsonb "content", default: []
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_dashboard_apps_on_account_id"
    t.index ["user_id"], name: "index_dashboard_apps_on_user_id"
  end

  create_table "data_export_batches", force: :cascade do |t|
    t.bigint "data_export_id", null: false
    t.string "run_id", null: false
    t.integer "group_position", null: false
    t.integer "page_position", null: false
    t.bigint "conversation_ids", array: true
    t.jsonb "start_cursor"
    t.string "storage_prefix"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["data_export_id", "run_id", "group_position", "page_position"], name: "index_data_export_batches_on_run_and_position", unique: true
  end

  create_table "data_exports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "initiated_by_id"
    t.string "name", null: false
    t.string "data_type", default: "contacts", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "export_options", default: {}, null: false
    t.string "active_run_id"
    t.integer "processed_records", default: 0, null: false
    t.integer "total_records"
    t.text "error_message"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "notification_sent_at"
    t.datetime "artifacts_expired_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "id"], name: "index_active_data_exports_on_account_and_id", where: "(status = ANY (ARRAY[0, 1]))"
    t.index ["account_id", "id"], name: "index_data_exports_on_account_id_and_id"
    t.index ["completed_at"], name: "index_data_exports_on_unexpired_completion", where: "(artifacts_expired_at IS NULL)"
    t.index ["initiated_by_id"], name: "index_data_exports_on_initiated_by_id"
  end

  create_table "data_import_errors", force: :cascade do |t|
    t.bigint "data_import_id", null: false
    t.bigint "data_import_item_id"
    t.string "source_object_type"
    t.string "source_object_id"
    t.string "error_code", null: false
    t.text "message"
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["data_import_id"], name: "index_data_import_errors_on_data_import_id"
    t.index ["data_import_item_id"], name: "index_data_import_errors_on_data_import_item_id"
    t.index ["source_object_type", "source_object_id"], name: "idx_data_import_errors_on_source"
  end

  create_table "data_import_items", force: :cascade do |t|
    t.bigint "data_import_id", null: false
    t.string "source_provider", null: false
    t.string "source_object_type", null: false
    t.string "source_object_id", null: false
    t.integer "status", default: 0, null: false
    t.string "chatwoot_record_type"
    t.bigint "chatwoot_record_id"
    t.integer "attempt_count", default: 0, null: false
    t.string "last_error_code"
    t.text "last_error_message"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["data_import_id", "id"], name: "index_pending_data_import_items", where: "(status = 0)"
    t.index ["chatwoot_record_type", "chatwoot_record_id"], name: "idx_data_import_items_on_record"
    t.index ["data_import_id", "source_object_type", "source_object_id"], name: "idx_data_import_items_on_import_and_source", unique: true
    t.index ["data_import_id"], name: "index_data_import_items_on_data_import_id"
    t.index ["source_provider", "source_object_type", "source_object_id"], name: "idx_data_import_items_on_source"
  end

  create_table "data_import_mappings", force: :cascade do |t|
    t.integer "account_id", null: false
    t.bigint "data_import_id", null: false
    t.string "source_provider", null: false
    t.string "source_object_type", null: false
    t.string "source_object_id", null: false
    t.string "chatwoot_record_type", null: false
    t.bigint "chatwoot_record_id", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "source_provider", "source_object_type", "source_object_id"], name: "idx_data_import_mappings_on_account_and_source", unique: true
    t.index ["chatwoot_record_type", "chatwoot_record_id"], name: "idx_data_import_mappings_on_record"
    t.index ["data_import_id"], name: "index_data_import_mappings_on_data_import_id"
  end

  create_table "data_imports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "data_type", null: false
    t.integer "status", default: 0, null: false
    t.text "processing_errors"
    t.integer "total_records"
    t.integer "processed_records"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name"
    t.string "source_type"
    t.string "source_provider"
    t.jsonb "import_types", default: [], null: false
    t.integer "initiated_by_id"
    t.text "access_token"
    t.jsonb "source_metadata", default: {}, null: false
    t.jsonb "stats", default: {}, null: false
    t.jsonb "cursor", default: {}, null: false
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "abandoned_at"
    t.datetime "last_error_at"
    t.index ["account_id"], name: "index_data_imports_on_account_id"
    t.index ["initiated_by_id"], name: "index_data_imports_on_initiated_by_id"
    t.index ["source_provider"], name: "index_data_imports_on_source_provider"
  end

  create_table "email_templates", force: :cascade do |t|
    t.string "name", null: false
    t.text "body", null: false
    t.integer "account_id"
    t.integer "template_type", default: 1
    t.integer "locale", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "inbox_id"
    t.index ["account_id", "name", "template_type", "locale"], name: "index_email_templates_on_account_scope", unique: true, where: "(account_id IS NOT NULL) AND (inbox_id IS NULL)"
    t.index ["inbox_id", "name", "template_type", "locale"], name: "index_email_templates_on_inbox_scope", unique: true, where: "(inbox_id IS NOT NULL)"
    t.index ["inbox_id"], name: "index_email_templates_on_inbox_id"
    t.index ["name", "template_type", "locale"], name: "index_email_templates_on_installation_scope", unique: true, where: "(account_id IS NULL) AND (inbox_id IS NULL)"
  end

  create_table "folders", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "category_id", null: false
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "google_business_connections", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "connected_by_id"
    t.text "refresh_token"
    t.string "token_status", limit: 30, default: "missing", null: false
    t.string "token_error", limit: 255
    t.datetime "token_checked_at"
    t.datetime "connected_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "profiles_checked_at"
    t.string "google_account_name"
    t.string "google_account_title"
    t.index ["account_id"], name: "index_google_business_connections_on_account_id"
  end

  create_table "google_business_profiles", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "google_business_connection_id", null: false
    t.string "google_account_name", null: false
    t.string "location_name", null: false
    t.string "title", null: false
    t.string "address"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "lost_at"
    t.datetime "reviews_synced_at"
    t.datetime "reviews_full_sync_at"
    t.string "reviews_error", limit: 255
    t.decimal "average_rating", precision: 3, scale: 2
    t.integer "total_review_count"
    t.string "ai_mode", limit: 20, default: "off", null: false
    t.text "ai_instructions"
    t.datetime "ai_since"
    t.index ["account_id"], name: "index_google_business_profiles_on_account_id"
    t.index ["google_business_connection_id"], name: "index_google_business_profiles_on_connection_id"
    t.index ["location_name"], name: "index_google_business_profiles_on_location_name", unique: true
  end

  create_table "google_business_review_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "kind", limit: 20, null: false
    t.boolean "confirmed", default: true, null: false
    t.string "profile_title", null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "created_at"], name: "idx_on_account_id_created_at_c3c304c688"
    t.index ["user_id"], name: "index_google_business_review_events_on_user_id"
  end

  create_table "google_business_review_suggestions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "google_business_review_id", null: false
    t.string "status", limit: 20, null: false
    t.string "category", limit: 20
    t.text "text"
    t.string "error_code", limit: 60
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "idx_on_account_id_status_1dd490bb84"
    t.index ["google_business_review_id"], name: "index_google_business_review_suggestions_on_review_id", unique: true
  end

  create_table "google_business_reviews", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "google_business_profile_id", null: false
    t.string "external_id", null: false
    t.string "reviewer_name"
    t.integer "rating", limit: 2
    t.text "comment"
    t.datetime "reviewed_at", null: false
    t.datetime "review_updated_at", null: false
    t.text "reply_text"
    t.datetime "replied_at"
    t.string "reply_state", limit: 20
    t.string "reply_violation", limit: 100
    t.bigint "replied_by_id"
    t.datetime "synced_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "replied_by_ai", default: false, null: false
    t.index ["account_id", "review_updated_at"], name: "idx_on_account_id_review_updated_at_c50dbdcea5"
    t.index ["account_id", "reviewed_at"], name: "index_google_business_reviews_on_account_id_and_reviewed_at"
    t.index ["google_business_profile_id", "external_id"], name: "index_google_business_reviews_on_profile_and_external_id", unique: true
    t.index ["replied_by_id"], name: "index_google_business_reviews_on_replied_by_id"
    t.index ["synced_at"], name: "index_google_business_reviews_on_synced_at"
  end

  create_table "inbound_webhook_deliveries", force: :cascade do |t|
    t.string "provider", limit: 30, null: false
    t.integer "http_status", limit: 2
    t.string "error_type"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "request_data"
    t.jsonb "response_data"
    t.index ["created_at"], name: "index_inbound_webhook_deliveries_on_created_at"
    t.index ["provider", "id"], name: "index_inbound_webhook_deliveries_on_provider_and_id"
  end

  create_table "inbound_webhook_jobs", force: :cascade do |t|
    t.bigint "inbound_webhook_delivery_id", null: false
    t.string "job_id", null: false
    t.integer "state", limit: 2, default: 0, null: false
    t.string "error_type"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["inbound_webhook_delivery_id"], name: "index_inbound_webhook_jobs_on_inbound_webhook_delivery_id"
    t.index ["job_id"], name: "index_inbound_webhook_jobs_on_job_id", unique: true
  end

  create_table "inbox_assignment_policies", force: :cascade do |t|
    t.bigint "inbox_id", null: false
    t.bigint "assignment_policy_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assignment_policy_id"], name: "index_inbox_assignment_policies_on_assignment_policy_id"
    t.index ["inbox_id"], name: "index_inbox_assignment_policies_on_inbox_id", unique: true
  end

  create_table "inbox_capacity_limits", force: :cascade do |t|
    t.bigint "agent_capacity_policy_id", null: false
    t.bigint "inbox_id", null: false
    t.integer "conversation_limit", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agent_capacity_policy_id", "inbox_id"], name: "idx_on_agent_capacity_policy_id_inbox_id_71c7ec4caf", unique: true
    t.index ["agent_capacity_policy_id"], name: "index_inbox_capacity_limits_on_agent_capacity_policy_id"
    t.index ["inbox_id"], name: "index_inbox_capacity_limits_on_inbox_id"
  end

  create_table "inbox_members", id: :serial, force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "inbox_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["inbox_id", "user_id"], name: "index_inbox_members_on_inbox_id_and_user_id", unique: true
    t.index ["inbox_id"], name: "index_inbox_members_on_inbox_id"
  end

  create_table "inboxes", id: :serial, force: :cascade do |t|
    t.integer "channel_id", null: false
    t.integer "account_id", null: false
    t.string "name", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "channel_type"
    t.boolean "enable_auto_assignment", default: true
    t.boolean "greeting_enabled", default: false
    t.string "greeting_message"
    t.string "email_address"
    t.boolean "working_hours_enabled", default: false
    t.string "out_of_office_message"
    t.string "timezone", default: "UTC"
    t.boolean "enable_email_collect", default: true
    t.boolean "csat_survey_enabled", default: false
    t.boolean "allow_messages_after_resolved", default: true
    t.jsonb "auto_assignment_config", default: {}
    t.boolean "lock_to_single_conversation", default: false, null: false
    t.bigint "portal_id"
    t.integer "sender_name_type", default: 0, null: false
    t.string "business_name"
    t.jsonb "csat_config", default: {}, null: false
    t.integer "ai_reply_limit", default: 20, null: false
    t.datetime "deletion_requested_at"
    t.boolean "ai_typing_indicator", default: false, null: false
    t.jsonb "auto_reply_settings", default: {}, null: false
    t.index ["account_id"], name: "index_inboxes_on_account_id"
    t.index ["channel_id", "channel_type"], name: "index_inboxes_on_channel_id_and_channel_type"
    t.index ["portal_id"], name: "index_inboxes_on_portal_id"
  end

  create_table "instagram_comment_agents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.boolean "enabled", default: false, null: false
    t.text "instructions"
    t.string "team_topics", default: ["complaint", "price"], null: false, array: true
    t.string "knowledge_scope", limit: 20, default: "all", null: false
    t.bigint "knowledge_item_ids", default: [], null: false, array: true
    t.bigint "knowledge_file_ids", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_instagram_comment_agents_on_account_id", unique: true
  end

  create_table "instagram_comment_automation_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "automation_id", null: false
    t.bigint "instagram_comment_id", null: false
    t.bigint "conversation_id"
    t.string "person_external_id", null: false
    t.datetime "direct_sent_at"
    t.datetime "public_replied_at"
    t.datetime "finished_at"
    t.string "error_code", limit: 60
    t.integer "attempts", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "ai_asked_at"
    t.text "ai_reply"
    t.boolean "needs_approval", default: false, null: false
    t.bigint "approved_by_id"
    t.index ["account_id", "instagram_comment_id"], name: "index_instagram_automation_runs_to_approve", where: "((finished_at IS NULL) AND needs_approval)"
    t.index ["account_id"], name: "index_instagram_comment_automation_runs_on_account_id"
    t.index ["approved_by_id"], name: "index_instagram_comment_automation_runs_on_approved_by_id"
    t.index ["automation_id", "created_at"], name: "index_instagram_automation_runs_on_created_at"
    t.index ["automation_id", "person_external_id"], name: "index_instagram_automation_runs_on_person"
    t.index ["conversation_id"], name: "index_instagram_comment_automation_runs_on_conversation_id"
    t.index ["error_code", "instagram_comment_id"], name: "index_instagram_automation_runs_on_error_code", where: "((finished_at IS NOT NULL) AND (error_code IS NOT NULL))"
    t.index ["instagram_comment_id"], name: "idx_on_instagram_comment_id_4724093f01", unique: true
  end

  create_table "instagram_comment_automations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "name", limit: 100, null: false
    t.datetime "enabled_at"
    t.boolean "all_posts", default: false, null: false
    t.bigint "post_ids", default: [], null: false, array: true
    t.string "match_type", limit: 20, null: false
    t.string "keywords", default: [], null: false, array: true
    t.boolean "once_per_post", default: false, null: false
    t.text "public_replies", default: [], null: false, array: true
    t.text "direct_text"
    t.jsonb "direct_buttons", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "ai_mode", limit: 20, default: "off", null: false
    t.text "ai_instructions"
    t.integer "ai_daily_limit", default: 50, null: false
    t.string "ai_human_topics", default: ["complaint", "price", "offense"], null: false, array: true
    t.index ["account_id"], name: "index_instagram_comment_automations_on_account_id"
    t.index ["inbox_id"], name: "index_instagram_comment_automations_on_inbox_id"
  end

  create_table "instagram_comments", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "instagram_post_id", null: false
    t.string "external_id", null: false
    t.string "parent_external_id"
    t.string "from_external_id"
    t.string "username"
    t.text "text"
    t.boolean "from_me", default: false, null: false
    t.boolean "live", default: false, null: false
    t.boolean "hidden", default: false, null: false
    t.integer "like_count", default: 0, null: false
    t.datetime "commented_at", null: false
    t.datetime "last_activity_at", null: false
    t.datetime "answered_at"
    t.datetime "private_replied_at"
    t.datetime "deleted_at"
    t.bigint "user_id"
    t.bigint "conversation_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "ad_external_id"
    t.string "ad_title"
    t.datetime "ai_tried_at"
    t.string "ai_note", limit: 30
    t.text "permalink"
    t.index ["account_id"], name: "index_instagram_comments_on_account_id"
    t.index ["conversation_id"], name: "index_instagram_comments_on_conversation_id"
    t.index ["inbox_id", "commented_at"], name: "index_instagram_comments_on_inbox_id_and_commented_at"
    t.index ["inbox_id", "external_id"], name: "index_instagram_comments_on_inbox_id_and_external_id", unique: true
    t.index ["inbox_id", "instagram_post_id"], name: "index_instagram_comments_awaiting_reply", where: "((NOT from_me) AND (answered_at IS NULL))"
    t.index ["inbox_id", "last_activity_at"], name: "index_instagram_comments_on_threads", where: "(parent_external_id IS NULL)"
    t.index ["inbox_id", "parent_external_id"], name: "index_instagram_comments_on_inbox_id_and_parent_external_id"
    t.index ["instagram_post_id"], name: "index_instagram_comments_on_instagram_post_id"
    t.index ["user_id"], name: "index_instagram_comments_on_user_id"
  end

  create_table "instagram_posts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "external_id", null: false
    t.text "caption"
    t.string "media_type", limit: 40
    t.string "product_type", limit: 40
    t.text "permalink"
    t.text "thumbnail_url"
    t.datetime "posted_at"
    t.integer "comments_count", default: 0, null: false
    t.integer "like_count"
    t.datetime "comments_synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_instagram_posts_on_account_id"
    t.index ["inbox_id", "external_id"], name: "index_instagram_posts_on_inbox_id_and_external_id", unique: true
    t.index ["inbox_id", "posted_at"], name: "index_instagram_posts_on_inbox_id_and_posted_at"
  end

  create_table "installation_configs", force: :cascade do |t|
    t.string "name", null: false
    t.jsonb "serialized_value", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "locked", default: true, null: false
    t.index ["name", "created_at"], name: "index_installation_configs_on_name_and_created_at", unique: true
    t.index ["name"], name: "index_installation_configs_on_name", unique: true
  end

  create_table "integrations_hooks", force: :cascade do |t|
    t.integer "status", default: 1
    t.integer "inbox_id"
    t.integer "account_id"
    t.string "app_id"
    t.integer "hook_type", default: 0
    t.string "reference_id"
    t.string "access_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "settings", default: {}
    t.text "shopify_refresh_token"
  end

  create_table "labels", force: :cascade do |t|
    t.string "title"
    t.text "description"
    t.string "color", default: "#1f93ff", null: false
    t.boolean "show_on_sidebar"
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "applies_to", default: 0, null: false
    t.index ["account_id"], name: "index_labels_on_account_id"
    t.index ["title", "account_id"], name: "index_labels_on_title_and_account_id", unique: true
  end

  create_table "leaves", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.date "start_date", null: false
    t.date "end_date", null: false
    t.integer "leave_type", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.text "reason"
    t.bigint "approved_by_id"
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "index_leaves_on_account_id_and_status"
    t.index ["account_id"], name: "index_leaves_on_account_id"
    t.index ["approved_by_id"], name: "index_leaves_on_approved_by_id"
    t.index ["user_id"], name: "index_leaves_on_user_id"
  end

  create_table "lgpd_anonymizations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "requested_by_id"
    t.string "source", limit: 20, default: "manual", null: false
    t.string "status", limit: 20, default: "pending", null: false
    t.string "reason", limit: 500
    t.jsonb "counts", default: {}, null: false
    t.string "error_code", limit: 60
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "contact_id"], name: "index_lgpd_anonymizations_on_account_contact", unique: true
    t.index ["account_id", "created_at"], name: "index_lgpd_anonymizations_on_account_created"
    t.index ["requested_by_id"], name: "index_lgpd_anonymizations_on_requested_by_id"
  end

  create_table "lgpd_requests", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id"
    t.bigint "created_by_id"
    t.string "kind", limit: 20, null: false
    t.string "status", limit: 20, default: "open", null: false
    t.date "received_on", null: false
    t.date "due_on", null: false
    t.datetime "closed_at"
    t.string "notes", limit: 1000
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status", "due_on"], name: "index_lgpd_requests_on_account_status_due"
    t.index ["contact_id"], name: "index_lgpd_requests_on_contact_id", where: "(contact_id IS NOT NULL)"
    t.index ["created_by_id"], name: "index_lgpd_requests_on_created_by_id"
  end

  create_table "macro_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "macro_id"
    t.bigint "user_id"
    t.bigint "cancelled_by_id"
    t.string "macro_name", null: false
    t.jsonb "actions", default: [], null: false
    t.integer "cursor", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.datetime "waiting_since"
    t.datetime "wake_at"
    t.bigint "since_message_id"
    t.boolean "resolved_before_wait", default: false, null: false
    t.string "end_reason", limit: 60
    t.datetime "ended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_macro_runs_on_account_id"
    t.index ["cancelled_by_id"], name: "index_macro_runs_on_cancelled_by_id"
    t.index ["conversation_id", "macro_id"], name: "uniq_active_macro_run", unique: true, where: "(status = ANY (ARRAY[0, 1]))"
    t.index ["conversation_id"], name: "index_macro_runs_on_conversation_id"
    t.index ["macro_id"], name: "index_macro_runs_on_macro_id"
    t.index ["status", "wake_at"], name: "index_macro_runs_on_status_and_wake_at"
    t.index ["user_id"], name: "index_macro_runs_on_user_id"
  end

  create_table "macros", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.integer "visibility", default: 0
    t.bigint "created_by_id"
    t.bigint "updated_by_id"
    t.jsonb "actions", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "short_code"
    t.index "account_id, lower((short_code)::text)", name: "index_macros_on_account_id_and_short_code", unique: true, where: "(short_code IS NOT NULL)"
    t.index ["account_id"], name: "index_macros_on_account_id"
  end

  create_table "mailbox_drafts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "inbox_id"
    t.bigint "conversation_id"
    t.integer "forwarded_message_id"
    t.string "mode", default: "new", null: false
    t.text "to_emails", default: [], null: false, array: true
    t.text "cc_emails", default: [], null: false, array: true
    t.text "bcc_emails", default: [], null: false, array: true
    t.string "subject", limit: 998
    t.text "content"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id", "updated_at"], name: "index_mailbox_drafts_on_account_id_and_user_id_and_updated_at"
    t.index ["conversation_id"], name: "index_mailbox_drafts_on_conversation_id"
    t.index ["inbox_id"], name: "index_mailbox_drafts_on_inbox_id"
  end

  create_table "mailbox_stars", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id"], name: "index_mailbox_stars_on_account_id_and_user_id"
    t.index ["conversation_id"], name: "index_mailbox_stars_on_conversation_id"
    t.index ["user_id", "conversation_id"], name: "index_mailbox_stars_on_user_id_and_conversation_id", unique: true
  end

  create_table "mailbox_thread_states", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "moved_by_id"
    t.string "folder", null: false
    t.datetime "moved_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "folder"], name: "index_mailbox_thread_states_on_account_id_and_folder"
    t.index ["conversation_id"], name: "index_mailbox_thread_states_on_conversation_id", unique: true
  end

  create_table "mentions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "account_id", null: false
    t.datetime "mentioned_at", precision: nil, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_mentions_on_account_id"
    t.index ["conversation_id"], name: "index_mentions_on_conversation_id"
    t.index ["user_id", "conversation_id"], name: "index_mentions_on_user_id_and_conversation_id", unique: true
    t.index ["user_id"], name: "index_mentions_on_user_id"
  end

  create_table "message_reactions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "message_id", null: false
    t.integer "side", null: false
    t.string "emoji", limit: 64
    t.bigint "user_id"
    t.string "confirmed_emoji", limit: 64
    t.bigint "confirmed_user_id"
    t.integer "status", default: 0, null: false
    t.text "error"
    t.string "source_id"
    t.datetime "reacted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_message_reactions_on_account_id"
    t.index ["message_id", "side"], name: "index_message_reactions_on_message_id_and_side", unique: true
    t.index ["source_id"], name: "index_message_reactions_on_source_id"
    t.index ["user_id"], name: "index_message_reactions_on_user_id"
  end

  create_table "message_status_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "message_id", null: false
    t.string "event", null: false
    t.datetime "occurred_at", null: false
    t.text "external_error"
    t.datetime "created_at", null: false
    t.index ["account_id", "occurred_at"], name: "index_message_status_events_on_account_id_and_occurred_at"
    t.index ["message_id", "occurred_at"], name: "index_message_status_events_on_message_id_and_occurred_at"
  end

  create_table "messages", id: :serial, force: :cascade do |t|
    t.text "content"
    t.integer "account_id", null: false
    t.integer "inbox_id", null: false
    t.integer "conversation_id", null: false
    t.integer "message_type", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.boolean "private", default: false, null: false
    t.integer "status", default: 0
    t.text "source_id"
    t.integer "content_type", default: 0, null: false
    t.json "content_attributes", default: {}
    t.string "sender_type"
    t.bigint "sender_id"
    t.jsonb "external_source_ids", default: {}
    t.jsonb "additional_attributes", default: {}
    t.text "processed_message_content"
    t.jsonb "sentiment", default: {}
    t.index "((additional_attributes -> 'campaign_id'::text))", name: "index_messages_on_additional_attributes_campaign_id", using: :gin
    t.index ["account_id", "content_type", "created_at"], name: "idx_messages_account_content_created"
    t.index ["account_id", "created_at", "message_type"], name: "index_messages_on_account_created_type"
    t.index ["account_id", "inbox_id"], name: "index_messages_on_account_id_and_inbox_id"
    t.index ["account_id"], name: "index_messages_on_account_id"
    t.index ["account_id"], name: "index_messages_on_account_sent_templates", where: "(((sender_type)::text = 'User'::text) AND ((additional_attributes -> 'template_params'::text) IS NOT NULL))"
    t.index ["content"], name: "index_messages_on_content", opclass: :gin_trgm_ops, using: :gin
    t.index ["conversation_id", "account_id", "created_at"], name: "index_messages_on_conv_account_created_desc", order: { created_at: :desc }
    t.index ["conversation_id", "account_id", "message_type", "created_at"], name: "index_messages_on_conversation_account_type_created"
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
    t.index ["created_at"], name: "index_messages_on_created_at"
    t.index ["inbox_id"], name: "index_messages_on_inbox_id"
    t.index ["sender_type", "sender_id", "created_at"], name: "index_messages_on_sender_and_created"
    t.index ["sender_type", "sender_id"], name: "index_messages_on_sender_type_and_sender_id"
    t.index ["source_id"], name: "index_messages_on_source_id"
  end

  create_table "notes", force: :cascade do |t|
    t.text "content", null: false
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_notes_on_account_id"
    t.index ["contact_id"], name: "index_notes_on_contact_id"
    t.index ["user_id"], name: "index_notes_on_user_id"
  end

  create_table "notification_settings", force: :cascade do |t|
    t.integer "account_id"
    t.integer "user_id"
    t.integer "email_flags", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "push_flags", default: 0, null: false
    t.index ["account_id", "user_id"], name: "by_account_user", unique: true
  end

  create_table "notification_subscriptions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "subscription_type", null: false
    t.jsonb "subscription_attributes", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "identifier"
    t.index ["identifier"], name: "index_notification_subscriptions_on_identifier", unique: true
    t.index ["user_id"], name: "index_notification_subscriptions_on_user_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.integer "notification_type", null: false
    t.string "primary_actor_type", null: false
    t.bigint "primary_actor_id", null: false
    t.string "secondary_actor_type"
    t.bigint "secondary_actor_id"
    t.datetime "read_at", precision: nil
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "snoozed_until"
    t.datetime "last_activity_at", default: -> { "CURRENT_TIMESTAMP" }
    t.jsonb "meta", default: {}
    t.index ["account_id"], name: "index_notifications_on_account_id"
    t.index ["last_activity_at"], name: "index_notifications_on_last_activity_at"
    t.index ["primary_actor_type", "primary_actor_id"], name: "uniq_primary_actor_per_account_notifications"
    t.index ["secondary_actor_type", "secondary_actor_id"], name: "uniq_secondary_actor_per_account_notifications"
    t.index ["user_id", "account_id", "snoozed_until", "read_at"], name: "idx_notifications_performance"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "outbound_webhook_deliveries", force: :cascade do |t|
    t.string "delivery_id", limit: 64, null: false
    t.string "kind", limit: 30, null: false
    t.string "event", limit: 80
    t.bigint "account_id"
    t.string "host"
    t.integer "state", limit: 2, default: 0, null: false
    t.integer "http_status", limit: 2
    t.string "error_type"
    t.integer "attempts", limit: 2, default: 1, null: false
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "request_data"
    t.jsonb "attempts_data"
    t.index ["created_at"], name: "index_outbound_webhook_deliveries_on_created_at"
    t.index ["delivery_id"], name: "index_outbound_webhook_deliveries_on_delivery_id", unique: true
    t.index ["kind", "id"], name: "index_outbound_webhook_deliveries_on_kind_and_id"
  end

  create_table "platform_app_permissibles", force: :cascade do |t|
    t.bigint "platform_app_id", null: false
    t.string "permissible_type", null: false
    t.bigint "permissible_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["permissible_type", "permissible_id"], name: "index_platform_app_permissibles_on_permissibles"
    t.index ["platform_app_id", "permissible_id", "permissible_type"], name: "unique_permissibles_index", unique: true
    t.index ["platform_app_id"], name: "index_platform_app_permissibles_on_platform_app_id"
  end

  create_table "platform_apps", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "platform_banners", force: :cascade do |t|
    t.text "banner_message", null: false
    t.integer "banner_type", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "title"
    t.string "video_url"
  end

  create_table "platform_email_deliveries", force: :cascade do |t|
    t.string "delivery_key", limit: 64, null: false
    t.string "kind", limit: 40, null: false
    t.integer "state", limit: 2, null: false
    t.text "recipients", default: "", null: false
    t.bigint "account_id"
    t.string "reason", limit: 40
    t.string "server_code", limit: 20
    t.string "smtp_source", limit: 20
    t.string "sender"
    t.string "message_id"
    t.integer "attempts", limit: 2, default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_platform_email_deliveries_on_created_at"
    t.index ["delivery_key"], name: "index_platform_email_deliveries_on_delivery_key", unique: true
  end

  create_table "portals", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.string "custom_domain"
    t.string "color"
    t.string "homepage_link"
    t.string "page_title"
    t.text "header_text"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "config", default: {"allowed_locales" => ["en"]}
    t.boolean "archived", default: false
    t.bigint "channel_web_widget_id"
    t.jsonb "ssl_settings", default: {}, null: false
    t.index ["channel_web_widget_id"], name: "index_portals_on_channel_web_widget_id"
    t.index ["custom_domain"], name: "index_portals_on_custom_domain", unique: true
    t.index ["slug"], name: "index_portals_on_slug", unique: true
  end

  create_table "portals_members", id: false, force: :cascade do |t|
    t.bigint "portal_id", null: false
    t.bigint "user_id", null: false
    t.index ["portal_id", "user_id"], name: "index_portals_members_on_portal_id_and_user_id", unique: true
    t.index ["portal_id"], name: "index_portals_members_on_portal_id"
    t.index ["user_id"], name: "index_portals_members_on_user_id"
  end

  create_table "related_categories", force: :cascade do |t|
    t.bigint "category_id"
    t.bigint "related_category_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category_id", "related_category_id"], name: "index_related_categories_on_category_id_and_related_category_id", unique: true
    t.index ["related_category_id", "category_id"], name: "index_related_categories_on_related_category_id_and_category_id", unique: true
  end

  create_table "reporting_events", force: :cascade do |t|
    t.string "name"
    t.float "value"
    t.integer "account_id"
    t.integer "inbox_id"
    t.integer "user_id"
    t.integer "conversation_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.float "value_in_business_hours"
    t.datetime "event_start_time", precision: nil
    t.datetime "event_end_time", precision: nil
    t.index ["account_id", "created_at"], name: "index_reporting_events_on_account_id_and_created_at"
    t.index ["account_id", "name", "created_at"], name: "reporting_events__account_id__name__created_at"
    t.index ["account_id", "name", "inbox_id", "created_at"], name: "index_reporting_events_for_response_distribution"
    t.index ["account_id"], name: "index_reporting_events_on_account_id"
    t.index ["conversation_id"], name: "index_reporting_events_on_conversation_id"
    t.index ["created_at"], name: "index_reporting_events_on_created_at"
    t.index ["inbox_id"], name: "index_reporting_events_on_inbox_id"
    t.index ["name"], name: "index_reporting_events_on_name"
    t.index ["user_id"], name: "index_reporting_events_on_user_id"
  end

  create_table "reporting_events_rollups", force: :cascade do |t|
    t.integer "account_id", null: false
    t.date "date", null: false
    t.string "dimension_type", null: false
    t.bigint "dimension_id", null: false
    t.string "metric", null: false
    t.bigint "count", default: 0, null: false
    t.float "sum_value", default: 0.0, null: false
    t.float "sum_value_business_hours", default: 0.0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "date", "dimension_type", "dimension_id", "metric"], name: "index_rollup_unique_key", unique: true
    t.index ["account_id", "dimension_type", "date"], name: "index_rollup_summary"
    t.index ["account_id", "metric", "date"], name: "index_rollup_timeseries"
  end

  create_table "shopify_custom_apps", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "shop_domain", null: false
    t.string "client_id", null: false
    t.text "client_secret", null: false
    t.text "install_url", null: false
    t.boolean "enabled", default: true, null: false
    t.integer "installation_generation", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_shopify_custom_apps_on_account_id", unique: true
    t.index ["client_id"], name: "index_shopify_custom_apps_on_client_id", unique: true
    t.index ["shop_domain"], name: "index_shopify_custom_apps_on_shop_domain", unique: true
  end

  create_table "short_link_clicks", force: :cascade do |t|
    t.bigint "short_link_id", null: false
    t.bigint "account_id", null: false
    t.string "referrer_host", limit: 100
    t.string "device", limit: 10, null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "created_at"], name: "index_short_link_clicks_on_account_id_and_created_at"
    t.index ["created_at"], name: "index_short_link_clicks_on_created_at"
    t.index ["short_link_id", "created_at"], name: "index_short_link_clicks_on_short_link_id_and_created_at"
  end

  create_table "short_link_retired_slugs", force: :cascade do |t|
    t.string "slug", limit: 64, null: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.index ["slug"], name: "index_short_link_retired_slugs_on_slug", unique: true
  end

  create_table "short_links", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "created_by_id"
    t.string "slug", limit: 64, null: false
    t.text "destination_url", null: false
    t.string "title", limit: 120
    t.boolean "active", default: true, null: false
    t.datetime "expires_at"
    t.bigint "max_clicks"
    t.string "utm_source", limit: 100
    t.string "utm_medium", limit: 100
    t.string "utm_campaign", limit: 100
    t.string "utm_term", limit: 100
    t.string "utm_content", limit: 100
    t.bigint "clicks_count", default: 0, null: false
    t.datetime "last_clicked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_short_links_on_account_id_and_created_at"
    t.index ["created_by_id"], name: "index_short_links_on_created_by_id"
    t.index ["slug"], name: "index_short_links_on_slug", unique: true
  end

  create_table "sla_events", force: :cascade do |t|
    t.bigint "applied_sla_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "account_id", null: false
    t.bigint "sla_policy_id", null: false
    t.bigint "inbox_id", null: false
    t.integer "event_type"
    t.jsonb "meta", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_sla_events_on_account_id"
    t.index ["applied_sla_id"], name: "index_sla_events_on_applied_sla_id"
    t.index ["conversation_id"], name: "index_sla_events_on_conversation_id"
    t.index ["inbox_id"], name: "index_sla_events_on_inbox_id"
    t.index ["sla_policy_id"], name: "index_sla_events_on_sla_policy_id"
  end

  create_table "sla_policies", force: :cascade do |t|
    t.string "name", null: false
    t.float "first_response_time_threshold"
    t.float "next_response_time_threshold"
    t.boolean "only_during_business_hours", default: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "description"
    t.float "resolution_time_threshold"
    t.index ["account_id"], name: "index_sla_policies_on_account_id"
  end

  create_table "social_media_collection_items", force: :cascade do |t|
    t.bigint "collection_id", null: false
    t.bigint "file_id", null: false
    t.datetime "created_at", null: false
    t.index ["collection_id", "file_id"], name: "idx_on_collection_id_file_id_c79483ddec", unique: true
    t.index ["file_id"], name: "index_social_media_collection_items_on_file_id"
  end

  create_table "social_media_collections", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 80, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, lower((name)::text)", name: "index_social_media_collections_on_account_and_name", unique: true
  end

  create_table "social_media_files", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "created_by_id"
    t.string "name", null: false
    t.string "kind", limit: 10, null: false
    t.bigint "byte_size", null: false
    t.integer "width"
    t.integer "height"
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_social_media_files_on_account_id_and_created_at"
    t.index ["created_by_id"], name: "index_social_media_files_on_created_by_id"
  end

  create_table "social_publication_files", force: :cascade do |t|
    t.bigint "publication_id", null: false
    t.bigint "file_id", null: false
    t.integer "position", null: false
    t.datetime "created_at", null: false
    t.index ["file_id"], name: "index_social_publication_files_on_file_id"
    t.index ["publication_id", "position"], name: "index_social_publication_files_on_publication_id_and_position", unique: true
  end

  create_table "social_publication_targets", force: :cascade do |t|
    t.bigint "publication_id", null: false
    t.bigint "inbox_id"
    t.string "status", limit: 12, default: "waiting", null: false
    t.string "step", limit: 12
    t.datetime "step_at"
    t.string "container_id"
    t.string "child_ids", default: [], null: false, array: true
    t.integer "attempts", default: 0, null: false
    t.datetime "next_attempt_at"
    t.uuid "lock_token"
    t.datetime "locked_until"
    t.string "external_id"
    t.text "permalink"
    t.datetime "published_at"
    t.string "error_kind", limit: 30
    t.text "error_detail"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "google_business_profile_id"
    t.index ["google_business_profile_id"], name: "index_social_publication_targets_on_google_business_profile_id"
    t.index ["inbox_id"], name: "index_social_publication_targets_on_inbox_id"
    t.index ["next_attempt_at"], name: "index_social_publication_targets_due", where: "((status)::text = 'publishing'::text)"
    t.index ["publication_id", "google_business_profile_id"], name: "index_social_publication_targets_on_google_profile", unique: true
    t.index ["publication_id", "inbox_id"], name: "idx_on_publication_id_inbox_id_a476eb479d", unique: true
    t.check_constraint "num_nonnulls(inbox_id, google_business_profile_id) = 1", name: "social_publication_targets_one_network"
  end

  create_table "social_publications", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "created_by_id"
    t.uuid "request_id", null: false
    t.text "caption"
    t.text "link"
    t.string "image_format", limit: 10, default: "original", null: false
    t.string "status", limit: 12, default: "draft", null: false
    t.datetime "scheduled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kind", limit: 5, default: "post", null: false
    t.string "mentions", default: [], null: false, array: true
    t.bigint "story_rule_id"
    t.jsonb "google_post", default: {}, null: false
    t.index ["account_id", "request_id"], name: "index_social_publications_on_account_id_and_request_id", unique: true
    t.index ["account_id", "status", "scheduled_at"], name: "idx_on_account_id_status_scheduled_at_06bcf662ee"
    t.index ["created_by_id"], name: "index_social_publications_on_created_by_id"
    t.index ["scheduled_at"], name: "index_social_publications_due", where: "((status)::text = 'scheduled'::text)"
    t.index ["story_rule_id"], name: "index_social_publications_on_story_rule_id"
  end

  create_table "social_story_rule_inboxes", force: :cascade do |t|
    t.bigint "rule_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "created_at", null: false
    t.index ["inbox_id"], name: "index_social_story_rule_inboxes_on_inbox_id"
    t.index ["rule_id", "inbox_id"], name: "index_social_story_rule_inboxes_on_rule_id_and_inbox_id", unique: true
  end

  create_table "social_story_rules", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "created_by_id"
    t.string "name", null: false
    t.boolean "active", default: true, null: false
    t.bigint "file_id"
    t.bigint "collection_id"
    t.string "image_format", limit: 10, default: "whole", null: false
    t.string "mentions", default: [], null: false, array: true
    t.integer "weekdays", default: [], null: false, array: true
    t.string "times", default: [], null: false, array: true
    t.datetime "checked_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_social_story_rules_on_account_id"
    t.index ["collection_id"], name: "index_social_story_rules_on_collection_id"
    t.index ["created_by_id"], name: "index_social_story_rules_on_created_by_id"
    t.index ["file_id"], name: "index_social_story_rules_on_file_id"
  end

  create_table "social_story_slots", force: :cascade do |t|
    t.bigint "rule_id", null: false
    t.bigint "publication_id"
    t.datetime "runs_at", null: false
    t.string "error_kind", limit: 30
    t.text "error_detail"
    t.datetime "created_at", null: false
    t.index ["publication_id"], name: "index_social_story_slots_on_publication_id"
    t.index ["rule_id", "runs_at"], name: "index_social_story_slots_on_rule_id_and_runs_at", unique: true
  end

  create_table "support_case_events", force: :cascade do |t|
    t.bigint "support_case_id", null: false
    t.bigint "user_id"
    t.integer "message_id"
    t.string "kind", limit: 30, null: false
    t.text "content"
    t.text "customer_text"
    t.string "request_token", limit: 64
    t.string "delivery_status", limit: 20
    t.string "delivery_reason", limit: 60
    t.datetime "delivered_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id"], name: "index_support_case_events_on_message_id"
    t.index ["support_case_id", "id"], name: "index_support_case_events_on_support_case_id_and_id"
    t.index ["support_case_id", "request_token"], name: "index_support_case_events_on_support_case_id_and_request_token", unique: true, where: "(request_token IS NOT NULL)"
    t.index ["user_id"], name: "index_support_case_events_on_user_id"
  end

  create_table "support_cases", force: :cascade do |t|
    t.bigint "conversation_id", null: false
    t.bigint "opened_by_id"
    t.bigint "resolved_by_id"
    t.integer "source_message_id"
    t.string "title", limit: 160, null: false
    t.text "details", null: false
    t.text "resolution"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "acknowledged_by_id"
    t.datetime "acknowledged_at"
    t.bigint "crm_ai_agent_id"
    t.string "outcome", limit: 20
    t.string "waiting_on", limit: 20
    t.string "attention", limit: 20
    t.integer "reminders_sent", default: 0, null: false
    t.datetime "last_reminded_at"
    t.string "pending_question", limit: 160
    t.index ["acknowledged_by_id"], name: "index_support_cases_on_acknowledged_by_id"
    t.index ["conversation_id", "resolved_at", "created_at"], name: "idx_on_conversation_id_resolved_at_created_at_afef7e6004"
    t.index ["crm_ai_agent_id"], name: "index_support_cases_on_crm_ai_agent_id"
    t.index ["opened_by_id"], name: "index_support_cases_on_opened_by_id"
    t.index ["resolved_by_id"], name: "index_support_cases_on_resolved_by_id"
    t.index ["source_message_id"], name: "index_support_cases_on_source_message_id"
  end

  create_table "taggings", id: :serial, force: :cascade do |t|
    t.integer "tag_id"
    t.string "taggable_type"
    t.integer "taggable_id"
    t.string "tagger_type"
    t.integer "tagger_id"
    t.string "context", limit: 128
    t.datetime "created_at", precision: nil
    t.index ["context"], name: "index_taggings_on_context"
    t.index ["tag_id", "taggable_id", "taggable_type", "context", "tagger_id", "tagger_type"], name: "taggings_idx", unique: true
    t.index ["tag_id"], name: "index_taggings_on_tag_id"
    t.index ["taggable_id", "taggable_type", "context"], name: "index_taggings_on_taggable_id_and_taggable_type_and_context"
    t.index ["taggable_id", "taggable_type", "tagger_id", "context"], name: "taggings_idy"
    t.index ["taggable_id"], name: "index_taggings_on_taggable_id"
    t.index ["taggable_type"], name: "index_taggings_on_taggable_type"
    t.index ["tagger_id", "tagger_type"], name: "index_taggings_on_tagger_id_and_tagger_type"
    t.index ["tagger_id"], name: "index_taggings_on_tagger_id"
  end

  create_table "tags", id: :serial, force: :cascade do |t|
    t.string "name"
    t.integer "taggings_count", default: 0
    t.index "lower((name)::text) gin_trgm_ops", name: "tags_name_trgm_idx", using: :gin
    t.index ["name"], name: "index_tags_on_name", unique: true
  end

  create_table "team_members", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id", "user_id"], name: "index_team_members_on_team_id_and_user_id", unique: true
    t.index ["team_id"], name: "index_team_members_on_team_id"
    t.index ["user_id"], name: "index_team_members_on_user_id"
  end

  create_table "teams", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.boolean "allow_auto_assign", default: true
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "icon", default: ""
    t.string "icon_color", default: ""
    t.index ["account_id"], name: "index_teams_on_account_id"
    t.index ["name", "account_id"], name: "index_teams_on_name_and_account_id", unique: true
  end

  create_table "twilio_voice_calls", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "contact_id"
    t.bigint "conversation_id"
    t.bigint "message_id"
    t.bigint "agent_id"
    t.string "provider_call_id", null: false
    t.string "customer_call_sid"
    t.string "direction", default: "inbound", null: false
    t.string "status", default: "ringing", null: false
    t.string "from_number"
    t.string "to_number"
    t.string "conference_name"
    t.datetime "answered_at"
    t.datetime "ended_at"
    t.integer "duration_seconds"
    t.string "recording_sid"
    t.integer "recording_duration"
    t.string "twilio_status"
    t.integer "error_code"
    t.string "error_message"
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "display_id"
    t.index ["account_id", "created_at"], name: "index_twilio_voice_calls_on_account_id_and_created_at"
    t.index ["account_id", "display_id"], name: "index_twilio_voice_calls_on_account_id_and_display_id", unique: true
    t.index ["agent_id"], name: "index_twilio_voice_calls_on_agent_id"
    t.index ["contact_id"], name: "index_twilio_voice_calls_on_contact_id"
    t.index ["conversation_id"], name: "index_twilio_voice_calls_on_conversation_id"
    t.index ["customer_call_sid"], name: "index_twilio_voice_calls_on_customer_call_sid"
    t.index ["inbox_id", "status"], name: "index_twilio_voice_calls_on_inbox_id_and_status"
    t.index ["provider_call_id"], name: "index_twilio_voice_calls_on_provider_call_id", unique: true
  end

  create_table "twilio_voice_menus", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 60, null: false
    t.text "greeting", default: "", null: false
    t.integer "timeout_seconds", default: 5, null: false
    t.integer "max_attempts", default: 3, null: false
    t.jsonb "options", default: [], null: false
    t.jsonb "fallback", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "name"], name: "index_twilio_voice_menus_on_account_id_and_name", unique: true
  end

  create_table "user_sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "client_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.string "browser_name"
    t.string "browser_version"
    t.string "device_name"
    t.string "platform_name"
    t.string "platform_version"
    t.string "city"
    t.string "country"
    t.string "country_code"
    t.datetime "last_activity_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "client_id"], name: "index_user_sessions_on_user_id_and_client_id", unique: true
    t.index ["user_id"], name: "index_user_sessions_on_user_id"
  end

  create_table "users", id: :serial, force: :cascade do |t|
    t.string "provider", default: "email", null: false
    t.string "uid", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at", precision: nil
    t.datetime "remember_created_at", precision: nil
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at", precision: nil
    t.datetime "last_sign_in_at", precision: nil
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.string "confirmation_token"
    t.datetime "confirmed_at", precision: nil
    t.datetime "confirmation_sent_at", precision: nil
    t.string "unconfirmed_email"
    t.string "name", null: false
    t.string "display_name"
    t.string "email"
    t.json "tokens"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "pubsub_token"
    t.integer "availability", default: 0
    t.jsonb "ui_settings", default: {}
    t.jsonb "custom_attributes", default: {}
    t.string "type"
    t.text "message_signature"
    t.string "otp_secret"
    t.integer "consumed_timestep"
    t.boolean "otp_required_for_login", default: false
    t.text "otp_backup_codes"
    t.integer "device_trust_version", default: 0, null: false
    t.index ["email"], name: "index_users_on_email"
    t.index ["otp_required_for_login"], name: "index_users_on_otp_required_for_login"
    t.index ["otp_secret"], name: "index_users_on_otp_secret", unique: true
    t.index ["pubsub_token"], name: "index_users_on_pubsub_token", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["uid", "provider"], name: "index_users_on_uid_and_provider", unique: true
  end

  create_table "webhooks", force: :cascade do |t|
    t.integer "account_id"
    t.integer "inbox_id"
    t.text "url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "webhook_type", default: 0
    t.jsonb "subscriptions", default: ["conversation_status_changed", "conversation_updated", "conversation_created", "contact_created", "contact_updated", "message_created", "message_updated", "webwidget_triggered"]
    t.string "name"
    t.string "secret"
    t.integer "payload_format", default: 0, null: false
    t.boolean "custom_secret", default: false, null: false
    t.index ["account_id", "url"], name: "index_webhooks_on_account_id_and_url", unique: true
  end

  create_table "whatsapp_account_notices", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "business_account_id", limit: 64, null: false
    t.string "phone_number_id", limit: 64, default: "", null: false
    t.string "subject", limit: 120, null: false
    t.string "kind", limit: 60, null: false
    t.string "state", limit: 120, null: false
    t.jsonb "data", default: {}, null: false
    t.boolean "active", default: true, null: false
    t.datetime "occurred_at", null: false
    t.datetime "expires_at"
    t.datetime "notified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "business_account_id", "phone_number_id", "subject"], name: "index_whatsapp_account_notices_uniqueness", unique: true
  end

  create_table "whatsapp_flows", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "flow_id", null: false
    t.string "name", null: false
    t.string "status", default: "DRAFT", null: false
    t.jsonb "categories", default: [], null: false
    t.string "json_version"
    t.jsonb "validation_errors", default: [], null: false
    t.jsonb "screens", default: [], null: false
    t.jsonb "field_labels", default: {}, null: false
    t.jsonb "field_options", default: {}, null: false
    t.jsonb "contact_mapping", default: {}, null: false
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "flow_json"
    t.boolean "flow_json_pending", default: false, null: false
    t.datetime "removed_at"
    t.index ["account_id"], name: "index_whatsapp_flows_on_account_id"
    t.index ["inbox_id", "flow_id"], name: "index_whatsapp_flows_on_inbox_id_and_flow_id", unique: true
    t.index ["inbox_id"], name: "index_whatsapp_flows_on_inbox_id"
  end

  create_table "whatsapp_marketing_preferences", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.string "phone_number_id", limit: 64, null: false
    t.boolean "opted_out", default: false, null: false
    t.datetime "changed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "contact_id", "phone_number_id"], name: "index_whatsapp_marketing_preferences_uniqueness", unique: true
    t.index ["contact_id"], name: "index_whatsapp_marketing_preferences_on_contact_id"
  end

  create_table "whatsapp_service_window_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "contact_inbox_id", null: false
    t.bigint "conversation_id"
    t.string "event_key", null: false
    t.string "event_type", limit: 40, null: false
    t.string "direction", limit: 10
    t.string "status", limit: 20
    t.datetime "occurred_at", null: false
    t.string "effect", limit: 10, null: false
    t.string "reason", limit: 40, null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_whatsapp_service_window_events_on_account_id"
    t.index ["contact_inbox_id", "occurred_at"], name: "idx_on_contact_inbox_id_occurred_at_88979b3c56"
    t.index ["conversation_id"], name: "index_whatsapp_service_window_events_on_conversation_id"
    t.index ["event_type", "occurred_at"], name: "idx_on_event_type_occurred_at_189e8c93b7"
    t.index ["inbox_id", "event_key"], name: "index_whatsapp_service_window_events_on_inbox_id_and_event_key", unique: true
    t.index ["occurred_at"], name: "index_whatsapp_service_window_events_on_occurred_at"
  end

  create_table "whatsapp_service_windows", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "contact_inbox_id", null: false
    t.datetime "last_customer_window_activity_at"
    t.string "last_activity_type", limit: 40
    t.datetime "last_ad_interaction_at"
    t.datetime "free_entry_point_started_at"
    t.datetime "free_entry_point_expires_at"
    t.boolean "free_entry_point_expiry_from_meta", default: false, null: false
    t.string "free_entry_point_meta_id", limit: 120
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_whatsapp_service_windows_on_account_id"
    t.index ["contact_inbox_id"], name: "index_whatsapp_service_windows_on_contact_inbox_id", unique: true
    t.index ["inbox_id"], name: "index_whatsapp_service_windows_on_inbox_id"
  end

  create_table "whatsapp_voice_calls", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "contact_id"
    t.bigint "conversation_id"
    t.bigint "message_id"
    t.bigint "agent_id"
    t.string "provider_call_id", null: false
    t.string "direction", default: "inbound", null: false
    t.string "status", default: "ringing", null: false
    t.text "sdp_offer"
    t.text "sdp_answer"
    t.datetime "answered_at"
    t.datetime "ended_at"
    t.integer "duration_seconds"
    t.string "meta_status"
    t.integer "error_code"
    t.string "error_message"
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "display_id"
    t.index ["account_id", "created_at"], name: "index_whatsapp_voice_calls_on_account_id_and_created_at"
    t.index ["account_id", "display_id"], name: "index_whatsapp_voice_calls_on_account_id_and_display_id", unique: true
    t.index ["account_id"], name: "index_whatsapp_voice_calls_on_account_id"
    t.index ["agent_id"], name: "index_whatsapp_voice_calls_on_agent_id"
    t.index ["contact_id"], name: "index_whatsapp_voice_calls_on_contact_id"
    t.index ["conversation_id"], name: "index_whatsapp_voice_calls_on_conversation_id"
    t.index ["inbox_id", "status"], name: "index_whatsapp_voice_calls_on_inbox_id_and_status"
    t.index ["inbox_id"], name: "index_whatsapp_voice_calls_on_inbox_id"
    t.index ["message_id"], name: "index_whatsapp_voice_calls_on_message_id"
    t.index ["provider_call_id"], name: "index_whatsapp_voice_calls_on_provider_call_id", unique: true
  end

  create_table "working_hours", force: :cascade do |t|
    t.bigint "inbox_id"
    t.bigint "account_id"
    t.integer "day_of_week", null: false
    t.boolean "closed_all_day", default: false
    t.integer "open_hour"
    t.integer "open_minutes"
    t.integer "close_hour"
    t.integer "close_minutes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "open_all_day", default: false
    t.index ["account_id"], name: "index_working_hours_on_account_id"
    t.index ["inbox_id"], name: "index_working_hours_on_inbox_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "campaign_recipients", "accounts", on_delete: :cascade
  add_foreign_key "campaign_recipients", "campaigns", on_delete: :cascade
  add_foreign_key "campaign_recipients", "contacts", on_delete: :cascade
  add_foreign_key "campaign_recipients", "inboxes", on_delete: :cascade
  add_foreign_key "contact_blacklist_entries", "accounts", on_delete: :cascade
  add_foreign_key "contact_blacklist_entries", "contacts", on_delete: :nullify
  add_foreign_key "contact_blacklist_entries", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "contact_blacklist_identities", "accounts", on_delete: :cascade
  add_foreign_key "contact_blacklist_identities", "contact_blacklist_entries", on_delete: :cascade
  add_foreign_key "conversation_exports", "accounts", on_delete: :cascade
  add_foreign_key "conversation_exports", "conversations", on_delete: :cascade
  add_foreign_key "conversation_exports", "users", on_delete: :nullify
  add_foreign_key "conversation_monitor_daily_usages", "accounts", on_delete: :cascade
  add_foreign_key "conversation_monitor_evaluations", "accounts", on_delete: :cascade
  add_foreign_key "conversation_monitor_evaluations", "conversation_monitors", column: "monitor_id", on_delete: :cascade
  add_foreign_key "conversation_monitor_evaluations", "conversations", on_delete: :cascade
  add_foreign_key "conversation_monitor_scans", "conversation_monitors", column: "monitor_id", on_delete: :cascade
  add_foreign_key "conversation_monitor_work_items", "accounts", on_delete: :cascade
  add_foreign_key "conversation_monitor_work_items", "conversations", on_delete: :cascade
  add_foreign_key "conversation_monitors", "accounts", on_delete: :cascade
  add_foreign_key "conversation_monitors", "users", on_delete: :nullify
  add_foreign_key "conversation_reads", "accounts", on_delete: :cascade
  add_foreign_key "conversation_reads", "conversations", on_delete: :cascade
  add_foreign_key "conversation_reads", "users", on_delete: :cascade
  add_foreign_key "conversation_reminders", "accounts", on_delete: :cascade
  add_foreign_key "conversation_reminders", "conversations", on_delete: :cascade
  add_foreign_key "conversation_reminders", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "conversation_reminders", "users", on_delete: :cascade
  add_foreign_key "conversation_video_calls", "accounts", on_delete: :cascade
  add_foreign_key "conversation_video_calls", "conversations", on_delete: :cascade
  add_foreign_key "conversation_video_calls", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "conversation_video_calls", "users", column: "ended_by_id", on_delete: :nullify
  add_foreign_key "crm_ad_accounts", "accounts", on_delete: :cascade
  add_foreign_key "crm_ad_clicks", "accounts", on_delete: :cascade
  add_foreign_key "crm_ad_clicks", "contacts", on_delete: :nullify
  add_foreign_key "crm_ad_clicks", "conversations", on_delete: :nullify
  add_foreign_key "crm_ad_clicks", "crm_ads", column: "ad_id", on_delete: :cascade
  add_foreign_key "crm_ad_clicks", "inboxes", on_delete: :nullify
  add_foreign_key "crm_ad_clicks", "messages", on_delete: :nullify
  add_foreign_key "crm_ad_link_clicks", "crm_ad_links", column: "ad_link_id", on_delete: :cascade
  add_foreign_key "crm_ad_links", "accounts", on_delete: :cascade
  add_foreign_key "crm_ad_links", "inboxes", on_delete: :cascade
  add_foreign_key "crm_ad_spends", "accounts", on_delete: :cascade
  add_foreign_key "crm_ad_spends", "crm_ad_accounts", column: "ad_account_id", on_delete: :cascade
  add_foreign_key "crm_ads", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_action_approvals", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_action_approvals", "conversations", on_delete: :cascade
  add_foreign_key "crm_ai_action_approvals", "crm_ai_agents", on_delete: :nullify
  add_foreign_key "crm_ai_action_approvals", "crm_ai_tools", on_delete: :cascade
  add_foreign_key "crm_ai_action_approvals", "users", column: "decided_by_id", on_delete: :nullify
  add_foreign_key "crm_ai_action_events", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_agent_inboxes", "crm_ai_agents", on_delete: :cascade
  add_foreign_key "crm_ai_agent_inboxes", "inboxes", on_delete: :cascade
  add_foreign_key "crm_ai_agent_routes", "crm_ai_agents", column: "target_agent_id", on_delete: :cascade
  add_foreign_key "crm_ai_agent_routes", "crm_ai_agents", on_delete: :cascade
  add_foreign_key "crm_ai_agent_versions", "crm_ai_agents", on_delete: :cascade
  add_foreign_key "crm_ai_agent_versions", "crm_ai_mcp_accesses", column: "mcp_access_id", on_delete: :nullify
  add_foreign_key "crm_ai_agent_versions", "users", on_delete: :nullify
  add_foreign_key "crm_ai_background_runs", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_budget_alerts", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_budget_alerts", "users", column: "acknowledged_by_id", on_delete: :nullify
  add_foreign_key "crm_ai_conversation_agents", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_conversation_agents", "conversations", on_delete: :cascade
  add_foreign_key "crm_ai_conversation_agents", "crm_ai_agents", on_delete: :cascade
  add_foreign_key "crm_ai_conversation_analyses", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_conversation_analyses", "conversations", on_delete: :cascade
  add_foreign_key "crm_ai_agents", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_agents", "crm_ai_mcp_accesses", column: "draft_mcp_access_id", on_delete: :nullify
  add_foreign_key "crm_ai_agents", "users", column: "draft_saved_by_id", on_delete: :nullify
  add_foreign_key "crm_ai_audit_criteria", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_audit_reviews", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_audit_settings", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_audit_waits", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_audit_waits", "conversations", on_delete: :cascade
  add_foreign_key "crm_ai_conversation_agents", "crm_ai_router_intents", on_delete: :nullify
  add_foreign_key "crm_ai_deliveries", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_deliveries", "crm_ai_agents", column: "agent_id", on_delete: :nullify
  add_foreign_key "crm_ai_deliveries", "crm_ai_routines", column: "routine_id", on_delete: :nullify
  add_foreign_key "crm_ai_deliveries", "users", on_delete: :nullify
  add_foreign_key "crm_ai_evaluation_coachings", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_evaluation_coachings", "users", on_delete: :cascade
  add_foreign_key "crm_ai_handoffs", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_handoffs", "conversations", on_delete: :cascade
  add_foreign_key "crm_ai_learning_reads", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_learning_reads", "conversations", on_delete: :cascade
  add_foreign_key "crm_ai_mcp_accesses", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_mcp_accesses", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_ai_provider_keys", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_router_inboxes", "crm_ai_routers", on_delete: :cascade
  add_foreign_key "crm_ai_router_inboxes", "inboxes", on_delete: :cascade
  add_foreign_key "crm_ai_router_intents", "crm_ai_agents", on_delete: :cascade
  add_foreign_key "crm_ai_router_intents", "crm_ai_routers", on_delete: :cascade
  add_foreign_key "crm_ai_router_intents", "crm_funnel_stages", on_delete: :nullify
  add_foreign_key "crm_ai_routers", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_routers", "crm_ai_agents", column: "fallback_agent_id", on_delete: :nullify
  add_foreign_key "crm_ai_routines", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_routines", "crm_ai_agents", column: "agent_id", on_delete: :cascade
  add_foreign_key "crm_ai_routines", "users", on_delete: :nullify
  add_foreign_key "crm_ai_runs", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_runs", "conversations", on_delete: :cascade
  add_foreign_key "crm_ai_runs", "crm_ai_agents", on_delete: :nullify
  add_foreign_key "crm_ai_settings", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_team_activities", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_team_activities", "users", column: "decided_by_id", on_delete: :nullify
  add_foreign_key "crm_ai_team_activities", "users", on_delete: :nullify
  add_foreign_key "crm_ai_team_agents", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_team_messages", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_team_messages", "crm_ai_team_threads", column: "thread_id", on_delete: :cascade
  add_foreign_key "crm_ai_team_schedules", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_team_schedules", "crm_ai_team_threads", column: "thread_id", on_delete: :nullify
  add_foreign_key "crm_ai_team_schedules", "users", on_delete: :cascade
  add_foreign_key "crm_ai_team_threads", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_team_threads", "users", on_delete: :cascade
  add_foreign_key "crm_ai_tools", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_usages", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_voice_keys", "accounts", on_delete: :cascade
  add_foreign_key "crm_ai_web_search_keys", "accounts", on_delete: :cascade
  add_foreign_key "crm_campaign_recipients", "accounts", on_delete: :cascade
  add_foreign_key "crm_campaign_recipients", "contacts", on_delete: :cascade
  add_foreign_key "crm_campaign_recipients", "conversations", on_delete: :cascade
  add_foreign_key "crm_campaign_recipients", "crm_campaigns", column: "campaign_id", on_delete: :cascade
  add_foreign_key "crm_campaign_recipients", "crm_followup_runs", on_delete: :nullify
  add_foreign_key "crm_campaign_recipients", "crm_tasks", on_delete: :nullify
  add_foreign_key "crm_campaigns", "accounts", on_delete: :cascade
  add_foreign_key "crm_campaigns", "crm_followup_flows", column: "followup_flow_id", on_delete: :nullify
  add_foreign_key "crm_campaigns", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_campaigns", "users", column: "started_by_id", on_delete: :nullify
  add_foreign_key "crm_chatbot_inboxes", "crm_chatbots", column: "chatbot_id", on_delete: :cascade
  add_foreign_key "crm_chatbot_inboxes", "inboxes", on_delete: :cascade
  add_foreign_key "crm_chatbot_runs", "accounts", on_delete: :cascade
  add_foreign_key "crm_chatbot_runs", "conversations", on_delete: :cascade
  add_foreign_key "crm_chatbot_runs", "crm_chatbot_versions", column: "version_id", on_delete: :nullify
  add_foreign_key "crm_chatbot_runs", "crm_chatbots", column: "chatbot_id", on_delete: :cascade
  add_foreign_key "crm_chatbot_versions", "crm_chatbots", column: "chatbot_id", on_delete: :cascade
  add_foreign_key "crm_chatbot_versions", "users", on_delete: :nullify
  add_foreign_key "crm_chatbots", "accounts", on_delete: :cascade
  add_foreign_key "crm_chatbots", "users", column: "draft_saved_by_id", on_delete: :nullify
  add_foreign_key "crm_company_memories", "accounts", on_delete: :cascade
  add_foreign_key "crm_company_memories", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_company_memories", "users", column: "updated_by_id", on_delete: :nullify
  add_foreign_key "crm_contact_ai_blocks", "accounts", on_delete: :cascade
  add_foreign_key "crm_contact_ai_blocks", "contacts", on_delete: :cascade
  add_foreign_key "crm_contact_ai_blocks", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_contact_memories", "accounts", on_delete: :cascade
  add_foreign_key "crm_contact_memories", "contacts", on_delete: :cascade
  add_foreign_key "crm_contact_memories", "conversations", column: "source_conversation_id", on_delete: :nullify
  add_foreign_key "crm_contact_memories", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_contact_memory_reads", "accounts", on_delete: :cascade
  add_foreign_key "crm_contact_memory_reads", "conversations", on_delete: :cascade
  add_foreign_key "crm_contact_opt_outs", "accounts", on_delete: :cascade
  add_foreign_key "crm_contact_opt_outs", "contacts", on_delete: :cascade
  add_foreign_key "crm_contact_opt_outs", "messages", column: "source_message_id", on_delete: :nullify
  add_foreign_key "crm_contact_opt_outs", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_contact_owners", "accounts", on_delete: :cascade
  add_foreign_key "crm_contact_owners", "contacts", on_delete: :cascade
  add_foreign_key "crm_contact_owners", "users", column: "assigned_by_id", on_delete: :nullify
  add_foreign_key "crm_contact_owners", "users", on_delete: :cascade
  add_foreign_key "crm_conversion_events", "accounts", on_delete: :cascade
  add_foreign_key "crm_conversion_events", "contacts", on_delete: :nullify
  add_foreign_key "crm_conversion_events", "conversations", on_delete: :nullify
  add_foreign_key "crm_conversion_events", "crm_ad_clicks", column: "ad_click_id", on_delete: :nullify
  add_foreign_key "crm_conversion_events", "crm_ads", column: "ad_id", on_delete: :nullify
  add_foreign_key "crm_conversion_events", "crm_tasks", column: "task_id", on_delete: :nullify
  add_foreign_key "crm_conversion_events", "inboxes", on_delete: :nullify
  add_foreign_key "crm_followup_flows", "accounts", on_delete: :cascade
  add_foreign_key "crm_followup_flows", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_followup_run_events", "accounts", on_delete: :cascade
  add_foreign_key "crm_followup_run_events", "crm_followup_runs", column: "run_id", on_delete: :cascade
  add_foreign_key "crm_followup_runs", "accounts", on_delete: :cascade
  add_foreign_key "crm_followup_runs", "contacts", on_delete: :nullify
  add_foreign_key "crm_followup_runs", "conversations", on_delete: :cascade
  add_foreign_key "crm_followup_runs", "crm_followup_flows", column: "flow_id", on_delete: :cascade
  add_foreign_key "crm_followup_runs", "users", column: "started_by_id", on_delete: :nullify
  add_foreign_key "crm_funnel_inboxes", "accounts", on_delete: :cascade
  add_foreign_key "crm_funnel_inboxes", "crm_funnels", column: "funnel_id", on_delete: :cascade
  add_foreign_key "crm_funnel_inboxes", "inboxes", on_delete: :cascade
  add_foreign_key "crm_funnel_members", "accounts", on_delete: :cascade
  add_foreign_key "crm_funnel_members", "crm_funnels", column: "funnel_id", on_delete: :cascade
  add_foreign_key "crm_funnel_members", "users", on_delete: :cascade
  add_foreign_key "crm_funnel_stages", "accounts", on_delete: :cascade
  add_foreign_key "crm_funnel_stages", "crm_funnels", column: "funnel_id", on_delete: :cascade
  add_foreign_key "crm_funnels", "accounts", on_delete: :cascade
  add_foreign_key "crm_funnels", "users", column: "last_assigned_user_id", on_delete: :nullify
  add_foreign_key "crm_goals", "accounts", on_delete: :cascade
  add_foreign_key "crm_goals", "crm_funnels", column: "funnel_id", on_delete: :cascade
  add_foreign_key "crm_goals", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_goals", "users", on_delete: :cascade
  add_foreign_key "crm_google_connections", "accounts", on_delete: :cascade
  add_foreign_key "crm_google_connections", "users", column: "connected_by_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_chunks", "accounts", on_delete: :cascade
  add_foreign_key "crm_knowledge_chunks", "crm_knowledge_files", on_delete: :cascade
  add_foreign_key "crm_knowledge_files", "accounts", on_delete: :cascade
  add_foreign_key "crm_knowledge_files", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_items", "accounts", on_delete: :cascade
  add_foreign_key "crm_knowledge_items", "crm_ai_agents", on_delete: :cascade
  add_foreign_key "crm_knowledge_items", "crm_ai_mcp_accesses", column: "mcp_access_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_items", "crm_knowledge_items", column: "replaces_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_items", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_items", "users", column: "updated_by_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_suggestions", "accounts", on_delete: :cascade
  add_foreign_key "crm_knowledge_suggestions", "canned_responses", on_delete: :nullify
  add_foreign_key "crm_knowledge_suggestions", "contacts", on_delete: :cascade
  add_foreign_key "crm_knowledge_suggestions", "conversations", column: "source_conversation_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_suggestions", "crm_ai_agents", on_delete: :cascade
  add_foreign_key "crm_knowledge_suggestions", "crm_company_memories", column: "company_memory_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_suggestions", "crm_contact_memories", column: "contact_memory_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_suggestions", "crm_knowledge_items", column: "knowledge_item_id", on_delete: :nullify
  add_foreign_key "crm_knowledge_suggestions", "users", column: "reviewed_by_id", on_delete: :nullify
  add_foreign_key "crm_lead_changes", "accounts", on_delete: :cascade
  add_foreign_key "crm_lead_changes", "contacts", on_delete: :cascade
  add_foreign_key "crm_lead_changes", "crm_tasks", column: "task_id", on_delete: :nullify
  add_foreign_key "crm_lead_changes", "users", on_delete: :nullify
  add_foreign_key "crm_lead_marks", "accounts", on_delete: :cascade
  add_foreign_key "crm_lead_marks", "contacts", on_delete: :cascade
  add_foreign_key "crm_lead_marks", "crm_lead_rules", column: "rule_id", on_delete: :nullify
  add_foreign_key "crm_lead_marks", "crm_lead_sources", column: "lead_source_id", on_delete: :nullify
  add_foreign_key "crm_lead_marks", "crm_tasks", column: "status_task_id", on_delete: :nullify
  add_foreign_key "crm_lead_marks", "users", column: "marked_by_id", on_delete: :nullify
  add_foreign_key "crm_lead_marks", "users", column: "status_changed_by_id", on_delete: :nullify
  add_foreign_key "crm_lead_marks", "users", column: "unmarked_by_id", on_delete: :nullify
  add_foreign_key "crm_lead_rules", "accounts", on_delete: :cascade
  add_foreign_key "crm_lead_rules", "crm_funnel_stages", column: "stage_id", on_delete: :nullify
  add_foreign_key "crm_lead_rules", "crm_funnels", column: "funnel_id", on_delete: :nullify
  add_foreign_key "crm_lead_rules", "crm_lead_sources", column: "lead_source_id", on_delete: :nullify
  add_foreign_key "crm_lead_rules", "inboxes", on_delete: :nullify
  add_foreign_key "crm_lead_rules", "inboxes", column: "target_inbox_id", on_delete: :nullify
  add_foreign_key "crm_lead_rules", "labels", on_delete: :nullify
  add_foreign_key "crm_lead_rules", "users", column: "assignee_id", on_delete: :nullify
  add_foreign_key "crm_lead_rules", "whatsapp_flows", on_delete: :nullify
  add_foreign_key "crm_lead_source_events", "accounts", on_delete: :cascade
  add_foreign_key "crm_lead_source_events", "contacts", on_delete: :nullify
  add_foreign_key "crm_lead_source_events", "crm_lead_sources", column: "lead_source_id", on_delete: :cascade
  add_foreign_key "crm_lead_source_events", "crm_tasks", column: "task_id", on_delete: :nullify
  add_foreign_key "crm_lead_sources", "accounts", on_delete: :cascade
  add_foreign_key "crm_lead_sources", "crm_funnel_stages", column: "stage_id", on_delete: :nullify
  add_foreign_key "crm_lead_sources", "crm_funnels", column: "funnel_id", on_delete: :nullify
  add_foreign_key "crm_lead_sources", "crm_lead_rules", column: "converted_rule_id", on_delete: :nullify
  add_foreign_key "crm_lead_sources", "inboxes", on_delete: :nullify
  add_foreign_key "crm_lead_sources", "users", column: "default_assignee_id", on_delete: :nullify
  add_foreign_key "crm_lead_views", "accounts", on_delete: :cascade
  add_foreign_key "crm_lead_views", "users", on_delete: :cascade
  add_foreign_key "crm_meta_connections", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_connections", "channel_instagram", column: "ads_channel_id", on_delete: :nullify
  add_foreign_key "crm_meta_connections", "users", column: "terms_accepted_by_id", on_delete: :nullify
  add_foreign_key "crm_meta_datasets", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_datasets", "inboxes", on_delete: :cascade
  add_foreign_key "crm_outbound_messages", "accounts", on_delete: :cascade
  add_foreign_key "crm_outbound_messages", "conversations", on_delete: :cascade
  add_foreign_key "crm_outbound_messages", "inboxes", on_delete: :cascade
  add_foreign_key "crm_outbound_messages", "messages", on_delete: :nullify
  add_foreign_key "crm_send_guards", "accounts", on_delete: :cascade
  add_foreign_key "crm_send_guards", "inboxes", on_delete: :cascade
  add_foreign_key "crm_send_settings", "accounts", on_delete: :cascade
  add_foreign_key "crm_send_settings", "users", column: "paused_by_id", on_delete: :nullify
  add_foreign_key "crm_task_stage_changes", "accounts", on_delete: :cascade
  add_foreign_key "crm_task_stage_changes", "crm_funnel_stages", column: "from_stage_id", on_delete: :nullify
  add_foreign_key "crm_task_stage_changes", "crm_funnel_stages", column: "to_stage_id", on_delete: :cascade
  add_foreign_key "crm_task_stage_changes", "crm_funnels", column: "funnel_id", on_delete: :cascade
  add_foreign_key "crm_task_stage_changes", "crm_tasks", column: "task_id", on_delete: :cascade
  add_foreign_key "crm_task_stage_changes", "users", on_delete: :nullify
  add_foreign_key "crm_tasks", "accounts", on_delete: :cascade
  add_foreign_key "crm_tasks", "contacts", on_delete: :nullify
  add_foreign_key "crm_tasks", "conversations", on_delete: :nullify
  add_foreign_key "crm_tasks", "crm_funnel_stages", column: "stage_id"
  add_foreign_key "crm_tasks", "crm_funnels", column: "funnel_id", on_delete: :cascade
  add_foreign_key "crm_tasks", "users", column: "assignee_id", on_delete: :nullify
  add_foreign_key "crm_tasks", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "data_export_batches", "data_exports", on_delete: :cascade
  add_foreign_key "data_exports", "accounts"
  add_foreign_key "data_exports", "users", column: "initiated_by_id", on_delete: :nullify
  add_foreign_key "google_business_connections", "accounts", on_delete: :cascade
  add_foreign_key "google_business_connections", "users", column: "connected_by_id", on_delete: :nullify
  add_foreign_key "google_business_profiles", "accounts", on_delete: :cascade
  add_foreign_key "google_business_profiles", "google_business_connections", on_delete: :cascade
  add_foreign_key "google_business_review_events", "accounts", on_delete: :cascade
  add_foreign_key "google_business_review_events", "users", on_delete: :nullify
  add_foreign_key "google_business_review_suggestions", "accounts", on_delete: :cascade
  add_foreign_key "google_business_review_suggestions", "google_business_reviews", on_delete: :cascade
  add_foreign_key "google_business_reviews", "accounts", on_delete: :cascade
  add_foreign_key "google_business_reviews", "google_business_profiles", on_delete: :cascade
  add_foreign_key "google_business_reviews", "users", column: "replied_by_id", on_delete: :nullify
  add_foreign_key "inbound_webhook_jobs", "inbound_webhook_deliveries", on_delete: :cascade
  add_foreign_key "inboxes", "portals"
  add_foreign_key "instagram_comment_agents", "accounts", on_delete: :cascade
  add_foreign_key "instagram_comment_automation_runs", "accounts", on_delete: :cascade
  add_foreign_key "instagram_comment_automation_runs", "conversations", on_delete: :nullify
  add_foreign_key "instagram_comment_automation_runs", "instagram_comment_automations", column: "automation_id", on_delete: :cascade
  add_foreign_key "instagram_comment_automation_runs", "instagram_comments", on_delete: :cascade
  add_foreign_key "instagram_comment_automation_runs", "users", column: "approved_by_id", on_delete: :nullify
  add_foreign_key "instagram_comment_automations", "accounts", on_delete: :cascade
  add_foreign_key "instagram_comment_automations", "inboxes", on_delete: :cascade
  add_foreign_key "instagram_comments", "accounts", on_delete: :cascade
  add_foreign_key "instagram_comments", "conversations", on_delete: :nullify
  add_foreign_key "instagram_comments", "inboxes", on_delete: :cascade
  add_foreign_key "instagram_comments", "instagram_posts", on_delete: :cascade
  add_foreign_key "instagram_comments", "users", on_delete: :nullify
  add_foreign_key "instagram_posts", "accounts", on_delete: :cascade
  add_foreign_key "instagram_posts", "inboxes", on_delete: :cascade
  add_foreign_key "lgpd_anonymizations", "accounts", on_delete: :cascade
  add_foreign_key "lgpd_anonymizations", "users", column: "requested_by_id", on_delete: :nullify
  add_foreign_key "lgpd_requests", "accounts", on_delete: :cascade
  add_foreign_key "lgpd_requests", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "macro_runs", "accounts", on_delete: :cascade
  add_foreign_key "macro_runs", "conversations", on_delete: :cascade
  add_foreign_key "macro_runs", "macros", on_delete: :nullify
  add_foreign_key "macro_runs", "users", column: "cancelled_by_id", on_delete: :nullify
  add_foreign_key "macro_runs", "users", on_delete: :nullify
  add_foreign_key "mailbox_drafts", "accounts", on_delete: :cascade
  add_foreign_key "mailbox_drafts", "conversations", on_delete: :cascade
  add_foreign_key "mailbox_drafts", "inboxes", on_delete: :cascade
  add_foreign_key "mailbox_drafts", "messages", column: "forwarded_message_id", on_delete: :nullify
  add_foreign_key "mailbox_drafts", "users", on_delete: :cascade
  add_foreign_key "mailbox_stars", "accounts", on_delete: :cascade
  add_foreign_key "mailbox_stars", "conversations", on_delete: :cascade
  add_foreign_key "mailbox_stars", "users", on_delete: :cascade
  add_foreign_key "mailbox_thread_states", "accounts", on_delete: :cascade
  add_foreign_key "mailbox_thread_states", "conversations", on_delete: :cascade
  add_foreign_key "mailbox_thread_states", "users", column: "moved_by_id", on_delete: :nullify
  add_foreign_key "message_reactions", "accounts", on_delete: :cascade
  add_foreign_key "message_reactions", "messages", on_delete: :cascade
  add_foreign_key "message_reactions", "users", column: "confirmed_user_id", on_delete: :nullify
  add_foreign_key "message_reactions", "users", on_delete: :nullify
  add_foreign_key "message_status_events", "accounts", on_delete: :cascade
  add_foreign_key "message_status_events", "messages", on_delete: :cascade
  add_foreign_key "shopify_custom_apps", "accounts"
  add_foreign_key "short_links", "accounts", on_delete: :cascade
  add_foreign_key "short_links", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "social_media_collection_items", "social_media_collections", column: "collection_id", on_delete: :cascade
  add_foreign_key "social_media_collection_items", "social_media_files", column: "file_id", on_delete: :cascade
  add_foreign_key "social_media_collections", "accounts", on_delete: :cascade
  add_foreign_key "social_media_files", "accounts", on_delete: :cascade
  add_foreign_key "social_media_files", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "social_publication_files", "social_media_files", column: "file_id", on_delete: :cascade
  add_foreign_key "social_publication_files", "social_publications", column: "publication_id", on_delete: :cascade
  add_foreign_key "social_publication_targets", "google_business_profiles", on_delete: :cascade
  add_foreign_key "social_publication_targets", "inboxes", on_delete: :cascade
  add_foreign_key "social_publication_targets", "social_publications", column: "publication_id", on_delete: :cascade
  add_foreign_key "social_publications", "accounts", on_delete: :cascade
  add_foreign_key "social_publications", "social_story_rules", column: "story_rule_id", on_delete: :nullify
  add_foreign_key "social_publications", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "social_story_rule_inboxes", "inboxes", on_delete: :cascade
  add_foreign_key "social_story_rule_inboxes", "social_story_rules", column: "rule_id", on_delete: :cascade
  add_foreign_key "social_story_rules", "accounts", on_delete: :cascade
  add_foreign_key "social_story_rules", "social_media_collections", column: "collection_id", on_delete: :nullify
  add_foreign_key "social_story_rules", "social_media_files", column: "file_id", on_delete: :nullify
  add_foreign_key "social_story_rules", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "social_story_slots", "social_publications", column: "publication_id", on_delete: :nullify
  add_foreign_key "social_story_slots", "social_story_rules", column: "rule_id", on_delete: :cascade
  add_foreign_key "support_case_events", "messages", on_delete: :nullify
  add_foreign_key "support_case_events", "support_cases", on_delete: :cascade
  add_foreign_key "support_case_events", "users", on_delete: :nullify
  add_foreign_key "support_cases", "conversations", on_delete: :cascade
  add_foreign_key "support_cases", "crm_ai_agents", on_delete: :nullify
  add_foreign_key "support_cases", "messages", column: "source_message_id", on_delete: :nullify
  add_foreign_key "support_cases", "users", column: "acknowledged_by_id", on_delete: :nullify
  add_foreign_key "support_cases", "users", column: "opened_by_id", on_delete: :nullify
  add_foreign_key "support_cases", "users", column: "resolved_by_id", on_delete: :nullify
  add_foreign_key "twilio_voice_calls", "accounts", on_delete: :cascade
  add_foreign_key "twilio_voice_calls", "contacts", on_delete: :nullify
  add_foreign_key "twilio_voice_calls", "conversations", on_delete: :nullify
  add_foreign_key "twilio_voice_calls", "inboxes", on_delete: :cascade
  add_foreign_key "twilio_voice_calls", "messages", on_delete: :nullify
  add_foreign_key "twilio_voice_calls", "users", column: "agent_id", on_delete: :nullify
  add_foreign_key "twilio_voice_menus", "accounts", on_delete: :cascade
  add_foreign_key "user_sessions", "users"
  add_foreign_key "whatsapp_account_notices", "accounts", on_delete: :cascade
  add_foreign_key "whatsapp_flows", "accounts", on_delete: :cascade
  add_foreign_key "whatsapp_flows", "inboxes", on_delete: :cascade
  add_foreign_key "whatsapp_marketing_preferences", "accounts", on_delete: :cascade
  add_foreign_key "whatsapp_marketing_preferences", "contacts", on_delete: :cascade
  add_foreign_key "whatsapp_service_window_events", "accounts", on_delete: :cascade
  add_foreign_key "whatsapp_service_window_events", "contact_inboxes", on_delete: :cascade
  add_foreign_key "whatsapp_service_window_events", "conversations", on_delete: :nullify
  add_foreign_key "whatsapp_service_window_events", "inboxes", on_delete: :cascade
  add_foreign_key "whatsapp_service_windows", "accounts", on_delete: :cascade
  add_foreign_key "whatsapp_service_windows", "contact_inboxes", on_delete: :cascade
  add_foreign_key "whatsapp_service_windows", "inboxes", on_delete: :cascade
  add_foreign_key "whatsapp_voice_calls", "accounts", on_delete: :cascade
  add_foreign_key "whatsapp_voice_calls", "contacts", on_delete: :nullify
  add_foreign_key "whatsapp_voice_calls", "conversations", on_delete: :nullify
  add_foreign_key "whatsapp_voice_calls", "inboxes", on_delete: :cascade
  add_foreign_key "whatsapp_voice_calls", "messages", on_delete: :nullify
  add_foreign_key "whatsapp_voice_calls", "users", column: "agent_id", on_delete: :nullify
  create_trigger("accounts_after_insert_row_tr", :generated => true, :compatibility => 1).
      on("accounts").
      after(:insert).
      for_each(:row) do
    "execute format('create sequence IF NOT EXISTS conv_dpid_seq_%s', NEW.id);"
  end

  create_trigger("conversations_before_insert_row_tr", :generated => true, :compatibility => 1).
      on("conversations").
      before(:insert).
      for_each(:row) do
    "NEW.display_id := nextval('conv_dpid_seq_' || NEW.account_id);"
  end

  create_trigger("camp_dpid_before_insert", :generated => true, :compatibility => 1).
      on("accounts").
      name("camp_dpid_before_insert").
      after(:insert).
      for_each(:row) do
    "execute format('create sequence IF NOT EXISTS camp_dpid_seq_%s', NEW.id);"
  end

  create_trigger("campaigns_before_insert_row_tr", :generated => true, :compatibility => 1).
      on("campaigns").
      before(:insert).
      for_each(:row) do
    "NEW.display_id := nextval('camp_dpid_seq_' || NEW.account_id);"
  end

  create_trigger("call_dpid_before_insert", :generated => true, :compatibility => 1).
      on("accounts").
      name("call_dpid_before_insert").
      after(:insert).
      for_each(:row) do
    "execute format('create sequence IF NOT EXISTS call_dpid_seq_%s', NEW.id);"
  end

  create_trigger("whatsapp_voice_calls_before_insert_row_tr", :generated => true, :compatibility => 1).
      on("whatsapp_voice_calls").
      before(:insert).
      for_each(:row) do
    "NEW.display_id := nextval('call_dpid_seq_' || NEW.account_id);"
  end

  create_trigger("twilio_voice_calls_before_insert_row_tr", :generated => true, :compatibility => 1).
      on("twilio_voice_calls").
      before(:insert).
      for_each(:row) do
    "NEW.display_id := nextval('call_dpid_seq_' || NEW.account_id);"
  end

  create_trigger("conversation_video_calls_before_insert_row_tr", :generated => true, :compatibility => 1).
      on("conversation_video_calls").
      before(:insert).
      for_each(:row) do
    "NEW.display_id := nextval('call_dpid_seq_' || NEW.account_id);"
  end

end
