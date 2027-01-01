class CreateProposalReviewComments < ActiveRecord::Migration[8.1]
  def change
    create_table :proposal_review_comments do |t|
      t.references :conference, null: false, foreign_key: true
      t.references :proposal, null: false, foreign_key: true
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.text :body, null: false
      t.timestamps
    end

    add_index :proposal_review_comments, [ :proposal_id, :created_at ]
    add_index :proposal_review_comments, [ :conference_id, :created_at ]
  end
end
