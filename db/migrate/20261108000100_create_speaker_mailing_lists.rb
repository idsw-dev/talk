class CreateSpeakerMailingLists < ActiveRecord::Migration[8.1]
  def change
    create_table :speaker_mailing_lists do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :name, null: false
      t.string :subject
      t.text :body
      t.timestamps
    end
    create_table :speaker_mailing_recipients do |t|
      t.references :speaker_mailing_list, null: false, foreign_key: true
      t.string :name
      t.string :email, null: false
      t.timestamps
      t.index [ :speaker_mailing_list_id, :email ], unique: true
    end
    create_table :speaker_mailings do |t|
      t.references :speaker_mailing_list, null: false, foreign_key: true
      t.string :confirmation_digest, null: false, index: { unique: true }
      t.timestamps
    end
  end
end
