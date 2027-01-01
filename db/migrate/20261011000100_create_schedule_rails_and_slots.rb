class CreateScheduleRailsAndSlots < ActiveRecord::Migration[8.1]
  def change
    create_table :schedule_rails do |t|
      t.references :conference, null: false, foreign_key: true
      t.text :content, null: false
      t.datetime :starts_at, null: false
      t.timestamps
    end

    create_table :schedule_slots do |t|
      t.references :schedule_rail, null: false, foreign_key: true
      t.references :proposal, null: true, foreign_key: { on_delete: :nullify }
      t.integer :position, null: false
      t.datetime :starts_at, null: false
      t.integer :duration_minutes, null: false
      t.text :content, null: false
      t.integer :buffer_before_minutes, null: false, default: 0
      t.integer :buffer_after_minutes, null: false, default: 0
      t.timestamps
    end

    add_index :schedule_rails, [ :conference_id, :starts_at ]
    add_index :schedule_slots, [ :schedule_rail_id, :position ], unique: true
  end
end
