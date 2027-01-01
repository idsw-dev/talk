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

ActiveRecord::Schema[8.1].define(version: 2026_05_31_000200) do
  create_table "audit_events", force: :cascade do |t|
    t.string "action", null: false
    t.bigint "actor_id"
    t.string "actor_type"
    t.text "after_snapshot_json"
    t.text "before_snapshot_json"
    t.bigint "conference_id"
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.text "metadata_json", default: "{}", null: false
    t.string "request_id"
    t.string "session_id"
    t.boolean "snapshot_truncated", default: false, null: false
    t.bigint "target_id"
    t.string "target_type"
    t.string "user_agent"
    t.index ["action"], name: "index_audit_events_on_action"
    t.index ["actor_type", "actor_id"], name: "index_audit_events_on_actor_type_and_actor_id"
    t.index ["conference_id"], name: "index_audit_events_on_conference_id"
    t.index ["created_at"], name: "index_audit_events_on_created_at"
    t.index ["request_id"], name: "index_audit_events_on_request_id"
    t.index ["target_type", "target_id"], name: "index_audit_events_on_target_type_and_target_id"
  end
end
