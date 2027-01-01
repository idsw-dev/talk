class CreateReviewSystem < ActiveRecord::Migration[8.1]
  def change
    create_table :rubrics do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :name, null: false
      t.boolean :active, null: false, default: true
      t.boolean :committee_comments_enabled, null: false, default: true
      t.timestamps
    end
    add_index :rubrics, [ :conference_id, :active ]

    create_table :rubric_criteria do |t|
      t.references :rubric, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :rubric_criteria, [ :rubric_id, :position ]

    create_table :rubric_levels do |t|
      t.references :rubric, null: false, foreign_key: true
      t.string :label, null: false
      t.text :description
      t.integer :score, null: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :rubric_levels, [ :rubric_id, :score ], unique: true

    create_table :reviewer_assignments do |t|
      t.references :conference, null: false, foreign_key: true
      t.references :proposal, null: false, foreign_key: true
      t.references :reviewer, null: false, foreign_key: { to_table: :users }
      t.references :rubric, null: false, foreign_key: true
      t.references :assigned_by, foreign_key: { to_table: :users }
      t.string :status, null: false, default: "assigned"
      t.datetime :started_at
      t.datetime :conflicted_at
      t.text :conflict_reason
      t.timestamps
    end
    add_index :reviewer_assignments, [ :proposal_id, :reviewer_id ], unique: true, name: "idx_assignments_proposal_reviewer"
    add_index :reviewer_assignments, [ :conference_id, :status ]
    add_index :reviewer_assignments, [ :reviewer_id, :status ]

    create_table :reviews do |t|
      t.references :reviewer_assignment, null: false, foreign_key: true, index: { unique: true }
      t.string :status, null: false, default: "draft"
      t.string :recommendation
      t.text :private_notes
      t.text :committee_comments
      t.datetime :submitted_at
      t.timestamps
    end

    create_table :review_scores do |t|
      t.references :review, null: false, foreign_key: true
      t.references :rubric_criterion, null: false, foreign_key: { to_table: :rubric_criteria }
      t.references :rubric_level, null: false, foreign_key: true
      t.timestamps
    end
    add_index :review_scores, [ :review_id, :rubric_criterion_id ], unique: true, name: "idx_review_scores_review_criterion"

    add_column :proposals, :review_state, :string, null: false, default: "reviewing"
    add_column :proposals, :shortlisted_at, :datetime
    add_column :proposals, :identity_revealed_at, :datetime
    add_index :proposals, :review_state
  end
end
