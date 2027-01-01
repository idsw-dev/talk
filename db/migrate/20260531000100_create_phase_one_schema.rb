class CreatePhaseOneSchema < ActiveRecord::Migration[8.1]
  def change
    create_table :conferences do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.text :description
      t.date :starts_on
      t.date :ends_on
      t.string :location_name
      t.string :timezone, null: false, default: "UTC"
      t.string :contact_email
      t.string :status, null: false, default: "draft"
      t.timestamps
    end
    add_index :conferences, :slug, unique: true
    add_index :conferences, :status

    create_table :cfp_settings do |t|
      t.references :conference, null: false, foreign_key: true, index: { unique: true }
      t.datetime :opens_at
      t.datetime :closes_at
      t.datetime :edit_deadline_at
      t.string :public_title
      t.text :public_intro
      t.text :eligibility_notes
      t.text :review_process_notes
      t.boolean :blind_review_enabled, null: false, default: true
      t.datetime :published_at
      t.timestamps
    end
    create_table :tracks do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :tracks, [ :conference_id, :position ]

    create_table :session_formats do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.integer :default_duration_minutes
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :session_formats, [ :conference_id, :position ]

    create_table :audience_levels do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :audience_levels, [ :conference_id, :position ]

    create_table :proposal_tags do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :name, null: false
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :proposal_tags, [ :conference_id, :name ], unique: true

    create_table :users do |t|
      t.string :email, null: false
      t.datetime :last_login_at
      t.timestamps
    end
    add_index :users, :email, unique: true

    create_table :user_roles do |t|
      t.references :user, null: false, foreign_key: true
      t.references :conference, null: false, foreign_key: true
      t.string :role, null: false
      t.timestamps
    end
    add_index :user_roles, [ :user_id, :conference_id, :role ], unique: true
    add_index :user_roles, [ :conference_id, :role ]

    create_table :login_tokens do |t|
      t.references :user, foreign_key: true
      t.string :email, null: false
      t.string :token_digest, null: false
      t.string :purpose, null: false, default: "login"
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.string :requested_ip
      t.string :requested_user_agent
      t.timestamps
    end
    add_index :login_tokens, :token_digest, unique: true
    add_index :login_tokens, :email
    add_index :login_tokens, :expires_at

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :session_id, null: false
      t.text :data, null: false, default: "{}"
      t.datetime :expires_at
      t.datetime :last_seen_at
      t.string :ip_address
      t.string :user_agent
      t.datetime :revoked_at
      t.timestamps
    end
    add_index :sessions, :session_id, unique: true
    add_index :sessions, :expires_at
    add_index :sessions, :revoked_at

    create_table :speaker_profiles do |t|
      t.references :user, null: false, foreign_key: true, index: { unique: true }
      t.string :name, null: false
      t.text :bio
      t.string :job_title
      t.string :affiliation
      t.string :location
      t.string :timezone
      t.string :website_url
      t.string :social_url
      t.text :organizer_notes
      t.timestamps
    end
    create_table :proposals do |t|
      t.references :conference, null: false, foreign_key: true
      t.references :speaker_profile, null: false, foreign_key: true
      t.string :title, null: false, default: "Untitled proposal"
      t.text :abstract
      t.references :session_format, foreign_key: true
      t.references :track, foreign_key: true
      t.references :audience_level, foreign_key: true
      t.integer :duration_minutes
      t.text :audience
      t.text :key_takeaways
      t.string :status, null: false, default: "draft"
      t.datetime :submitted_at
      t.datetime :withdrawn_at
      t.datetime :last_saved_at
      t.timestamps
    end
    add_index :proposals, :status
    add_index :proposals, :submitted_at

    create_table :proposal_links do |t|
      t.references :proposal, null: false, foreign_key: true
      t.string :url, null: false
      t.string :label
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :proposal_links, [ :proposal_id, :position ]

    create_table :proposal_taggings do |t|
      t.references :proposal, null: false, foreign_key: true
      t.references :proposal_tag, null: false, foreign_key: true
      t.datetime :created_at, null: false
    end
    add_index :proposal_taggings, [ :proposal_id, :proposal_tag_id ], unique: true

    create_table :co_speakers do |t|
      t.references :proposal, null: false, foreign_key: true
      t.string :name, null: false
      t.string :email
      t.text :bio
      t.string :affiliation
      t.integer :position, null: false, default: 0
      t.datetime :confirmation_email_sent_at
      t.timestamps
    end
    add_index :co_speakers, [ :proposal_id, :position ]
    add_index :co_speakers, :email

    create_table :custom_questions do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :label, null: false
      t.text :help_text
      t.string :question_type, null: false
      t.boolean :required, null: false, default: false
      t.string :visibility, null: false, default: "reviewer_visible"
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.text :settings_json, null: false, default: "{}"
      t.timestamps
    end
    add_index :custom_questions, [ :conference_id, :position ]
    add_index :custom_questions, [ :conference_id, :active ]

    create_table :custom_question_options do |t|
      t.references :custom_question, null: false, foreign_key: true
      t.string :label, null: false
      t.string :value, null: false
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :custom_question_options, [ :custom_question_id, :position ], name: "idx_question_options_position"
    add_index :custom_question_options, [ :custom_question_id, :value ], unique: true, name: "idx_question_options_value"

    create_table :proposal_answers do |t|
      t.references :proposal, null: false, foreign_key: true
      t.references :custom_question, null: false, foreign_key: true
      t.text :answer_text
      t.text :answer_json, null: false, default: "{}"
      t.timestamps
    end
    add_index :proposal_answers, [ :proposal_id, :custom_question_id ], unique: true

    create_table :email_templates do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :template_key, null: false
      t.string :subject, null: false
      t.text :body, null: false
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :email_templates, [ :conference_id, :template_key ], unique: true

    create_table :email_deliveries do |t|
      t.references :conference, foreign_key: true
      t.string :template_key, null: false
      t.string :recipient_email, null: false
      t.string :subject, null: false
      t.text :body_snapshot, null: false
      t.string :delivery_mode, null: false
      t.string :provider
      t.string :provider_message_id
      t.string :status, null: false, default: "pending"
      t.text :error_message
      t.text :metadata_json, null: false, default: "{}"
      t.string :deliverable_type
      t.bigint :deliverable_id
      t.datetime :sent_at
      t.datetime :failed_at
      t.timestamps
    end
    add_index :email_deliveries, :recipient_email
    add_index :email_deliveries, :status
    add_index :email_deliveries, [ :deliverable_type, :deliverable_id ]
  end
end
