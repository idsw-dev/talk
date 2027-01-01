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

ActiveRecord::Schema[8.1].define(version: 2026_11_09_000100) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "api_keys", force: :cascade do |t|
    t.string "access_level", null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.datetime "last_used_at"
    t.string "name", null: false
    t.datetime "revoked_at"
    t.string "token_digest", null: false
    t.string "token_prefix", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["conference_id"], name: "index_api_keys_on_conference_id"
    t.index ["token_digest"], name: "index_api_keys_on_token_digest", unique: true
    t.index ["user_id", "conference_id", "access_level"], name: "index_api_keys_on_user_id_and_conference_id_and_access_level"
    t.index ["user_id"], name: "index_api_keys_on_user_id"
  end

  create_table "audience_levels", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id", "position"], name: "index_audience_levels_on_conference_id_and_position"
    t.index ["conference_id"], name: "index_audience_levels_on_conference_id"
  end

  create_table "cfp_settings", force: :cascade do |t|
    t.boolean "blind_review_enabled", default: true, null: false
    t.datetime "closes_at"
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.datetime "edit_deadline_at"
    t.text "eligibility_notes"
    t.datetime "opens_at"
    t.text "public_intro"
    t.string "public_title"
    t.datetime "published_at"
    t.text "review_process_notes"
    t.datetime "updated_at", null: false
    t.index ["conference_id"], name: "index_cfp_settings_on_conference_id", unique: true
  end

  create_table "co_speakers", force: :cascade do |t|
    t.string "affiliation"
    t.text "bio"
    t.datetime "confirmation_email_sent_at"
    t.datetime "created_at", null: false
    t.string "email"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.integer "proposal_id", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_co_speakers_on_email"
    t.index ["proposal_id", "position"], name: "index_co_speakers_on_proposal_id_and_position"
    t.index ["proposal_id"], name: "index_co_speakers_on_proposal_id"
  end

  create_table "conferences", force: :cascade do |t|
    t.string "contact_email"
    t.datetime "created_at", null: false
    t.text "description"
    t.date "ends_on"
    t.string "location_name"
    t.string "name", null: false
    t.string "slug", null: false
    t.date "starts_on"
    t.string "status", default: "draft", null: false
    t.string "submission_notification_email"
    t.string "timezone", default: "UTC", null: false
    t.datetime "updated_at", null: false
    t.string "inbound_email_address"
    t.datetime "inbox_receiving_started_at"
    t.datetime "inbox_last_synced_at"
    t.string "inbox_sync_error"
    t.index ["inbound_email_address"], name: "index_conferences_on_inbound_email_address", unique: true
    t.index ["slug"], name: "index_conferences_on_slug", unique: true
    t.index ["status"], name: "index_conferences_on_status"
  end

  create_table "custom_question_options", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.integer "custom_question_id", null: false
    t.string "label", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "value", null: false
    t.index ["custom_question_id", "position"], name: "idx_question_options_position"
    t.index ["custom_question_id", "value"], name: "idx_question_options_value", unique: true
    t.index ["custom_question_id"], name: "index_custom_question_options_on_custom_question_id"
  end

  create_table "custom_questions", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.text "help_text"
    t.string "label", null: false
    t.integer "position", default: 0, null: false
    t.string "question_type", null: false
    t.boolean "required", default: false, null: false
    t.text "settings_json", default: "{}", null: false
    t.datetime "updated_at", null: false
    t.string "visibility", default: "reviewer_visible", null: false
    t.index ["conference_id", "active"], name: "index_custom_questions_on_conference_id_and_active"
    t.index ["conference_id", "position"], name: "index_custom_questions_on_conference_id_and_position"
    t.index ["conference_id"], name: "index_custom_questions_on_conference_id"
  end

  create_table "email_deliveries", force: :cascade do |t|
    t.text "body_snapshot", null: false
    t.integer "conference_id"
    t.datetime "created_at", null: false
    t.bigint "deliverable_id"
    t.string "deliverable_type"
    t.datetime "delivery_claim_expires_at"
    t.string "delivery_claim_token"
    t.string "delivery_mode", null: false
    t.text "error_message"
    t.datetime "failed_at"
    t.datetime "first_provider_attempt_at"
    t.text "metadata_json", default: "{}", null: false
    t.string "provider"
    t.datetime "provider_accepted_at"
    t.string "provider_message_id"
    t.text "provider_result_json", default: "{}", null: false
    t.string "recipient_email", null: false
    t.integer "retry_of_id"
    t.datetime "sent_at"
    t.string "status", default: "pending", null: false
    t.string "subject", null: false
    t.string "template_key", null: false
    t.datetime "updated_at", null: false
    t.text "variables_json", default: "{}", null: false
    t.index ["conference_id"], name: "index_email_deliveries_on_conference_id"
    t.index ["deliverable_type", "deliverable_id", "template_key"], name: "index_active_generic_talk_deliveries", unique: true, where: "status IN ('pending', 'sent') AND deliverable_type = 'Proposal' AND template_key = 'talk_generic'"
    t.index ["deliverable_type", "deliverable_id", "template_key"], name: "index_active_talk_decision_deliveries", unique: true, where: "status IN ('pending', 'sent') AND ((deliverable_type = 'TalkInvitation' AND template_key = 'talk_accepted') OR (deliverable_type = 'Proposal' AND template_key = 'talk_rejected'))"
    t.index ["deliverable_type", "deliverable_id"], name: "index_email_deliveries_on_deliverable_type_and_deliverable_id"
    t.index ["deliverable_type", "deliverable_id"], name: "index_one_email_on_talk_response", unique: true, where: "deliverable_type = 'TalkInvitationResponse'"
    t.index ["recipient_email"], name: "index_email_deliveries_on_recipient_email"
    t.index ["retry_of_id"], name: "index_email_deliveries_on_retry_of_id"
    t.index ["status"], name: "index_email_deliveries_on_status"
  end

  create_table "email_templates", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.text "body", null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.string "subject", null: false
    t.string "template_key", null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id", "template_key"], name: "index_email_templates_on_conference_id_and_template_key", unique: true
    t.index ["conference_id"], name: "index_email_templates_on_conference_id"
  end

  create_table "inbox_push_deliveries", force: :cascade do |t|
    t.integer "incoming_email_id", null: false
    t.integer "organizer_push_subscription_id", null: false
    t.string "status", default: "pending", null: false
    t.string "claim_token"
    t.datetime "claim_expires_at"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["incoming_email_id", "organizer_push_subscription_id"], name: "index_inbox_push_on_email_and_subscription", unique: true
    t.index ["incoming_email_id"], name: "index_inbox_push_deliveries_on_incoming_email_id"
    t.index ["organizer_push_subscription_id"], name: "index_inbox_push_on_subscription"
  end

  create_table "inbox_replies", force: :cascade do |t|
    t.integer "incoming_email_id", null: false
    t.integer "user_id"
    t.string "submission_token", null: false
    t.string "recipient_email", null: false
    t.string "subject", null: false
    t.text "body", null: false
    t.string "message_id", null: false
    t.string "thread_key", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["incoming_email_id"], name: "index_inbox_replies_on_incoming_email_id"
    t.index ["message_id"], name: "index_inbox_replies_on_message_id", unique: true
    t.index ["submission_token"], name: "index_inbox_replies_on_submission_token", unique: true
    t.index ["thread_key"], name: "index_inbox_replies_on_thread_key"
    t.index ["user_id"], name: "index_inbox_replies_on_user_id"
  end

  create_table "incoming_email_reads", force: :cascade do |t|
    t.integer "incoming_email_id", null: false
    t.integer "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["incoming_email_id", "user_id"], name: "index_incoming_email_reads_on_incoming_email_id_and_user_id", unique: true
    t.index ["incoming_email_id"], name: "index_incoming_email_reads_on_incoming_email_id"
    t.index ["user_id"], name: "index_incoming_email_reads_on_user_id"
  end

  create_table "incoming_emails", force: :cascade do |t|
    t.integer "conference_id", null: false
    t.string "provider_email_id", null: false
    t.string "webhook_id"
    t.string "from_address"
    t.string "subject"
    t.text "recipients_json", default: "[]", null: false
    t.text "headers_json", default: "{}", null: false
    t.text "attachment_metadata_json", default: "[]", null: false
    t.text "text_body"
    t.text "html_body"
    t.string "message_id"
    t.string "status", default: "pending", null: false
    t.string "import_error"
    t.datetime "received_at", null: false
    t.string "import_claim_token"
    t.datetime "import_claim_expires_at"
    t.datetime "imported_at"
    t.datetime "notifications_queued_at"
    t.boolean "notify_organizers", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "thread_key"
    t.index ["conference_id", "received_at"], name: "index_incoming_emails_on_conference_id_and_received_at"
    t.index ["conference_id", "thread_key"], name: "index_incoming_emails_on_conference_id_and_thread_key"
    t.index ["conference_id"], name: "index_incoming_emails_on_conference_id"
    t.index ["provider_email_id"], name: "index_incoming_emails_on_provider_email_id", unique: true
    t.index ["status", "updated_at"], name: "index_incoming_emails_on_status_and_updated_at"
    t.index ["webhook_id"], name: "index_incoming_emails_on_webhook_id", unique: true
  end

  create_table "login_tokens", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.datetime "expires_at", null: false
    t.string "purpose", default: "login", null: false
    t.string "requested_ip"
    t.string "requested_user_agent"
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.datetime "used_at"
    t.integer "user_id"
    t.index ["email"], name: "index_login_tokens_on_email"
    t.index ["expires_at"], name: "index_login_tokens_on_expires_at"
    t.index ["token_digest"], name: "index_login_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_login_tokens_on_user_id"
  end

  create_table "organizer_push_subscriptions", force: :cascade do |t|
    t.integer "conference_id", null: false
    t.integer "user_id", null: false
    t.integer "user_session_id", null: false
    t.text "endpoint", null: false
    t.string "endpoint_digest", null: false
    t.string "p256dh", null: false
    t.string "auth_key", null: false
    t.string "vapid_public_key", null: false
    t.string "device_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id", "user_id", "endpoint_digest"], name: "index_push_subscriptions_on_owner_and_endpoint", unique: true
    t.index ["conference_id"], name: "index_organizer_push_subscriptions_on_conference_id"
    t.index ["user_id"], name: "index_organizer_push_subscriptions_on_user_id"
    t.index ["user_session_id"], name: "index_organizer_push_subscriptions_on_user_session_id"
  end

  create_table "passkey_ceremonies", force: :cascade do |t|
    t.text "challenge", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "operation", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.integer "user_session_id", null: false
    t.index ["expires_at"], name: "index_passkey_ceremonies_on_expires_at"
    t.index ["user_id"], name: "index_passkey_ceremonies_on_user_id"
    t.index ["user_session_id", "operation", "consumed_at"], name: "idx_passkey_ceremonies_for_verification"
    t.index ["user_session_id"], name: "index_passkey_ceremonies_on_user_session_id"
  end

  create_table "passkey_credentials", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_used_at"
    t.string "name", null: false
    t.text "public_key", null: false
    t.integer "sign_count", default: 0, null: false
    t.text "transports_json", default: "[]", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.text "webauthn_id", null: false
    t.index ["user_id"], name: "index_passkey_credentials_on_user_id"
    t.index ["webauthn_id"], name: "index_passkey_credentials_on_webauthn_id", unique: true
  end

  create_table "passkey_enrollment_links", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.integer "privileged_invitation_id"
    t.string "purpose", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.datetime "used_at"
    t.integer "user_id", null: false
    t.index ["expires_at"], name: "index_passkey_enrollment_links_on_expires_at"
    t.index ["privileged_invitation_id"], name: "index_passkey_enrollment_links_on_privileged_invitation_id"
    t.index ["token_digest"], name: "index_passkey_enrollment_links_on_token_digest", unique: true
    t.index ["user_id"], name: "index_passkey_enrollment_links_on_user_id"
  end

  create_table "privileged_invitations", force: :cascade do |t|
    t.datetime "accepted_at"
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.datetime "expires_at", null: false
    t.integer "invited_by_id", null: false
    t.datetime "revoked_at"
    t.string "role", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["conference_id", "email", "role"], name: "idx_on_conference_id_email_role_a0ec0fc24a"
    t.index ["conference_id"], name: "index_privileged_invitations_on_conference_id"
    t.index ["invited_by_id"], name: "index_privileged_invitations_on_invited_by_id"
    t.index ["token_digest"], name: "index_privileged_invitations_on_token_digest", unique: true
    t.index ["user_id"], name: "index_privileged_invitations_on_user_id"
  end

  create_table "proposal_answers", force: :cascade do |t|
    t.text "answer_json", default: "{}", null: false
    t.text "answer_text"
    t.datetime "created_at", null: false
    t.integer "custom_question_id", null: false
    t.integer "proposal_id", null: false
    t.datetime "updated_at", null: false
    t.index ["custom_question_id"], name: "index_proposal_answers_on_custom_question_id"
    t.index ["proposal_id", "custom_question_id"], name: "index_proposal_answers_on_proposal_id_and_custom_question_id", unique: true
    t.index ["proposal_id"], name: "index_proposal_answers_on_proposal_id"
  end

  create_table "proposal_links", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "label"
    t.integer "position", default: 0, null: false
    t.integer "proposal_id", null: false
    t.datetime "updated_at", null: false
    t.string "url", null: false
    t.index ["proposal_id", "position"], name: "index_proposal_links_on_proposal_id_and_position"
    t.index ["proposal_id"], name: "index_proposal_links_on_proposal_id"
  end

  create_table "proposal_review_comments", force: :cascade do |t|
    t.integer "author_id", null: false
    t.text "body", null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.integer "proposal_id", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_proposal_review_comments_on_author_id"
    t.index ["conference_id", "created_at"], name: "index_proposal_review_comments_on_conference_id_and_created_at"
    t.index ["conference_id"], name: "index_proposal_review_comments_on_conference_id"
    t.index ["proposal_id", "created_at"], name: "index_proposal_review_comments_on_proposal_id_and_created_at"
    t.index ["proposal_id"], name: "index_proposal_review_comments_on_proposal_id"
  end

  create_table "proposal_taggings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "proposal_id", null: false
    t.integer "proposal_tag_id", null: false
    t.index ["proposal_id", "proposal_tag_id"], name: "index_proposal_taggings_on_proposal_id_and_proposal_tag_id", unique: true
    t.index ["proposal_id"], name: "index_proposal_taggings_on_proposal_id"
    t.index ["proposal_tag_id"], name: "index_proposal_taggings_on_proposal_tag_id"
  end

  create_table "proposal_tags", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id", "name"], name: "index_proposal_tags_on_conference_id_and_name", unique: true
    t.index ["conference_id"], name: "index_proposal_tags_on_conference_id"
  end

  create_table "proposals", force: :cascade do |t|
    t.text "abstract"
    t.text "audience"
    t.integer "audience_level_id"
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.datetime "decided_at"
    t.string "decision", default: "pending", null: false
    t.string "excerpt_summary", limit: 160
    t.datetime "identity_revealed_at"
    t.text "key_takeaways"
    t.datetime "last_saved_at"
    t.string "review_state", default: "reviewing", null: false
    t.integer "session_format_id"
    t.datetime "shortlisted_at"
    t.integer "speaker_profile_id", null: false
    t.string "status", default: "draft", null: false
    t.datetime "submitted_at"
    t.string "title", default: "Untitled proposal", null: false
    t.integer "track_id"
    t.datetime "updated_at", null: false
    t.datetime "withdrawn_at"
    t.index ["audience_level_id"], name: "index_proposals_on_audience_level_id"
    t.index ["conference_id"], name: "index_proposals_on_conference_id"
    t.index ["review_state"], name: "index_proposals_on_review_state"
    t.index ["session_format_id"], name: "index_proposals_on_session_format_id"
    t.index ["speaker_profile_id"], name: "index_proposals_on_speaker_profile_id"
    t.index ["status"], name: "index_proposals_on_status"
    t.index ["submitted_at"], name: "index_proposals_on_submitted_at"
    t.index ["track_id"], name: "index_proposals_on_track_id"
  end

  create_table "review_scores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "review_id", null: false
    t.integer "rubric_criterion_id", null: false
    t.integer "rubric_level_id", null: false
    t.datetime "updated_at", null: false
    t.index ["review_id", "rubric_criterion_id"], name: "idx_review_scores_review_criterion", unique: true
    t.index ["review_id"], name: "index_review_scores_on_review_id"
    t.index ["rubric_criterion_id"], name: "index_review_scores_on_rubric_criterion_id"
    t.index ["rubric_level_id"], name: "index_review_scores_on_rubric_level_id"
  end

  create_table "reviewer_assignments", force: :cascade do |t|
    t.integer "assigned_by_id"
    t.integer "conference_id", null: false
    t.text "conflict_reason"
    t.datetime "conflicted_at"
    t.datetime "created_at", null: false
    t.integer "proposal_id", null: false
    t.integer "reviewer_id", null: false
    t.integer "rubric_id", null: false
    t.datetime "started_at"
    t.string "status", default: "assigned", null: false
    t.datetime "updated_at", null: false
    t.index ["assigned_by_id"], name: "index_reviewer_assignments_on_assigned_by_id"
    t.index ["conference_id", "status"], name: "index_reviewer_assignments_on_conference_id_and_status"
    t.index ["conference_id"], name: "index_reviewer_assignments_on_conference_id"
    t.index ["proposal_id", "reviewer_id"], name: "idx_assignments_proposal_reviewer", unique: true
    t.index ["proposal_id"], name: "index_reviewer_assignments_on_proposal_id"
    t.index ["reviewer_id", "status"], name: "index_reviewer_assignments_on_reviewer_id_and_status"
    t.index ["reviewer_id"], name: "index_reviewer_assignments_on_reviewer_id"
    t.index ["rubric_id"], name: "index_reviewer_assignments_on_rubric_id"
  end

  create_table "reviews", force: :cascade do |t|
    t.text "committee_comments"
    t.datetime "created_at", null: false
    t.text "private_notes"
    t.string "recommendation"
    t.integer "reviewer_assignment_id", null: false
    t.string "status", default: "draft", null: false
    t.datetime "submitted_at"
    t.datetime "updated_at", null: false
    t.index ["reviewer_assignment_id"], name: "index_reviews_on_reviewer_assignment_id", unique: true
  end

  create_table "rubric_criteria", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.integer "rubric_id", null: false
    t.datetime "updated_at", null: false
    t.index ["rubric_id", "position"], name: "index_rubric_criteria_on_rubric_id_and_position"
    t.index ["rubric_id"], name: "index_rubric_criteria_on_rubric_id"
  end

  create_table "rubric_levels", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.string "label", null: false
    t.integer "position", default: 0, null: false
    t.integer "rubric_id", null: false
    t.integer "score", null: false
    t.datetime "updated_at", null: false
    t.index ["rubric_id", "score"], name: "index_rubric_levels_on_rubric_id_and_score", unique: true
    t.index ["rubric_id"], name: "index_rubric_levels_on_rubric_id"
  end

  create_table "rubrics", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.boolean "committee_comments_enabled", default: true, null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id", "active"], name: "index_rubrics_on_conference_id_and_active"
    t.index ["conference_id"], name: "index_rubrics_on_conference_id"
  end

  create_table "schedule_rails", force: :cascade do |t|
    t.integer "conference_id", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.integer "schedule_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id", "starts_at"], name: "index_schedule_rails_on_conference_id_and_starts_at"
    t.index ["conference_id"], name: "index_schedule_rails_on_conference_id"
    t.index ["schedule_id"], name: "index_schedule_rails_on_schedule_id"
  end

  create_table "schedule_slots", force: :cascade do |t|
    t.integer "buffer_after_minutes", default: 0, null: false
    t.integer "buffer_before_minutes", default: 0, null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.integer "duration_minutes", null: false
    t.integer "position", null: false
    t.integer "proposal_id"
    t.integer "schedule_rail_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "updated_at", null: false
    t.index ["proposal_id"], name: "index_schedule_slots_on_proposal_id"
    t.index ["schedule_rail_id", "position"], name: "index_schedule_slots_on_schedule_rail_id_and_position", unique: true
    t.index ["schedule_rail_id"], name: "index_schedule_slots_on_schedule_rail_id"
  end

  create_table "schedules", force: :cascade do |t|
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id"], name: "index_schedules_on_conference_id"
  end

  create_table "session_formats", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.integer "default_duration_minutes"
    t.text "description"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id", "position"], name: "index_session_formats_on_conference_id_and_position"
    t.index ["conference_id"], name: "index_session_formats_on_conference_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "data", default: "{}", null: false
    t.datetime "expires_at"
    t.string "ip_address"
    t.datetime "last_seen_at"
    t.datetime "privileged_elevated_at"
    t.datetime "revoked_at"
    t.string "session_id", null: false
    t.string "step_up_operation"
    t.datetime "step_up_verified_at"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.integer "user_id", null: false
    t.index ["expires_at"], name: "index_sessions_on_expires_at"
    t.index ["revoked_at"], name: "index_sessions_on_revoked_at"
    t.index ["session_id"], name: "index_sessions_on_session_id", unique: true
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "speaker_mailing_lists", force: :cascade do |t|
    t.text "body"
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "subject"
    t.datetime "updated_at", null: false
    t.index ["conference_id"], name: "index_speaker_mailing_lists_on_conference_id"
  end

  create_table "speaker_mailing_recipients", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "name"
    t.integer "speaker_mailing_list_id", null: false
    t.datetime "updated_at", null: false
    t.index ["speaker_mailing_list_id", "email"], name: "idx_on_speaker_mailing_list_id_email_4b4f4e86b8", unique: true
    t.index ["speaker_mailing_list_id"], name: "index_speaker_mailing_recipients_on_speaker_mailing_list_id"
  end

  create_table "speaker_mailings", force: :cascade do |t|
    t.string "confirmation_digest", null: false
    t.datetime "created_at", null: false
    t.integer "speaker_mailing_list_id", null: false
    t.datetime "updated_at", null: false
    t.index ["confirmation_digest"], name: "index_speaker_mailings_on_confirmation_digest", unique: true
    t.index ["speaker_mailing_list_id"], name: "index_speaker_mailings_on_speaker_mailing_list_id"
  end

  create_table "speaker_profiles", force: :cascade do |t|
    t.string "affiliation"
    t.text "bio"
    t.datetime "created_at", null: false
    t.string "job_title"
    t.string "location"
    t.string "name", null: false
    t.text "organizer_notes"
    t.string "social_url"
    t.string "timezone"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.string "website_url"
    t.index ["user_id"], name: "index_speaker_profiles_on_user_id", unique: true
  end

  create_table "talk_invitation_responses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "decision", null: false
    t.datetime "responded_at", null: false
    t.integer "talk_invitation_id", null: false
    t.datetime "updated_at", null: false
    t.index ["talk_invitation_id"], name: "index_talk_invitation_responses_on_talk_invitation_id", unique: true
    t.check_constraint "decision IN ('accepted', 'rejected')", name: "talk_response_decision"
  end

  create_table "talk_invitations", force: :cascade do |t|
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.datetime "delivered_at"
    t.integer "email_delivery_id"
    t.datetime "expires_at"
    t.datetime "invalidated_at"
    t.integer "proposal_id", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.index ["email_delivery_id"], name: "index_talk_invitations_on_email_delivery_id"
    t.index ["expires_at"], name: "index_talk_invitations_on_expires_at"
    t.index ["proposal_id"], name: "index_open_talk_invitation_on_proposal", unique: true, where: "delivered_at IS NULL AND confirmed_at IS NULL AND invalidated_at IS NULL"
    t.index ["proposal_id"], name: "index_talk_invitations_on_proposal_id"
    t.index ["token_digest"], name: "index_talk_invitations_on_token_digest", unique: true
  end

  create_table "tracks", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["conference_id", "position"], name: "index_tracks_on_conference_id_and_position"
    t.index ["conference_id"], name: "index_tracks_on_conference_id"
  end

  create_table "user_roles", force: :cascade do |t|
    t.integer "conference_id", null: false
    t.datetime "created_at", null: false
    t.string "role", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["conference_id", "role"], name: "index_user_roles_on_conference_id_and_role"
    t.index ["conference_id"], name: "index_user_roles_on_conference_id"
    t.index ["user_id", "conference_id", "role"], name: "index_user_roles_on_user_id_and_conference_id_and_role", unique: true
    t.index ["user_id"], name: "index_user_roles_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.datetime "last_login_at"
    t.datetime "updated_at", null: false
    t.string "webauthn_user_handle"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["webauthn_user_handle"], name: "index_users_on_webauthn_user_handle", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "api_keys", "conferences"
  add_foreign_key "api_keys", "users"
  add_foreign_key "audience_levels", "conferences"
  add_foreign_key "cfp_settings", "conferences"
  add_foreign_key "co_speakers", "proposals"
  add_foreign_key "custom_question_options", "custom_questions"
  add_foreign_key "custom_questions", "conferences"
  add_foreign_key "email_deliveries", "conferences"
  add_foreign_key "email_deliveries", "email_deliveries", column: "retry_of_id"
  add_foreign_key "email_templates", "conferences"
  add_foreign_key "inbox_push_deliveries", "incoming_emails"
  add_foreign_key "inbox_push_deliveries", "organizer_push_subscriptions", on_delete: :cascade
  add_foreign_key "inbox_replies", "incoming_emails"
  add_foreign_key "inbox_replies", "users"
  add_foreign_key "incoming_email_reads", "incoming_emails"
  add_foreign_key "incoming_email_reads", "users"
  add_foreign_key "incoming_emails", "conferences"
  add_foreign_key "login_tokens", "users"
  add_foreign_key "organizer_push_subscriptions", "conferences"
  add_foreign_key "organizer_push_subscriptions", "sessions", column: "user_session_id", on_delete: :cascade
  add_foreign_key "organizer_push_subscriptions", "users"
  add_foreign_key "passkey_ceremonies", "sessions", column: "user_session_id", on_delete: :cascade
  add_foreign_key "passkey_ceremonies", "users"
  add_foreign_key "passkey_credentials", "users"
  add_foreign_key "passkey_enrollment_links", "privileged_invitations"
  add_foreign_key "passkey_enrollment_links", "users"
  add_foreign_key "privileged_invitations", "conferences"
  add_foreign_key "privileged_invitations", "users"
  add_foreign_key "privileged_invitations", "users", column: "invited_by_id"
  add_foreign_key "proposal_answers", "custom_questions"
  add_foreign_key "proposal_answers", "proposals"
  add_foreign_key "proposal_links", "proposals"
  add_foreign_key "proposal_review_comments", "conferences"
  add_foreign_key "proposal_review_comments", "proposals"
  add_foreign_key "proposal_review_comments", "users", column: "author_id"
  add_foreign_key "proposal_taggings", "proposal_tags"
  add_foreign_key "proposal_taggings", "proposals"
  add_foreign_key "proposal_tags", "conferences"
  add_foreign_key "proposals", "audience_levels"
  add_foreign_key "proposals", "conferences"
  add_foreign_key "proposals", "session_formats"
  add_foreign_key "proposals", "speaker_profiles"
  add_foreign_key "proposals", "tracks"
  add_foreign_key "review_scores", "reviews"
  add_foreign_key "review_scores", "rubric_criteria", column: "rubric_criterion_id"
  add_foreign_key "review_scores", "rubric_levels"
  add_foreign_key "reviewer_assignments", "conferences"
  add_foreign_key "reviewer_assignments", "proposals"
  add_foreign_key "reviewer_assignments", "rubrics"
  add_foreign_key "reviewer_assignments", "users", column: "assigned_by_id"
  add_foreign_key "reviewer_assignments", "users", column: "reviewer_id"
  add_foreign_key "reviews", "reviewer_assignments"
  add_foreign_key "rubric_criteria", "rubrics"
  add_foreign_key "rubric_levels", "rubrics"
  add_foreign_key "rubrics", "conferences"
  add_foreign_key "schedule_rails", "conferences"
  add_foreign_key "schedule_rails", "schedules"
  add_foreign_key "schedule_slots", "proposals", on_delete: :nullify
  add_foreign_key "schedule_slots", "schedule_rails"
  add_foreign_key "schedules", "conferences"
  add_foreign_key "session_formats", "conferences"
  add_foreign_key "sessions", "users"
  add_foreign_key "speaker_mailing_lists", "conferences"
  add_foreign_key "speaker_mailing_recipients", "speaker_mailing_lists"
  add_foreign_key "speaker_mailings", "speaker_mailing_lists"
  add_foreign_key "speaker_profiles", "users"
  add_foreign_key "talk_invitation_responses", "talk_invitations"
  add_foreign_key "talk_invitations", "email_deliveries"
  add_foreign_key "talk_invitations", "proposals"
  add_foreign_key "tracks", "conferences"
  add_foreign_key "user_roles", "conferences"
  add_foreign_key "user_roles", "users"
end
