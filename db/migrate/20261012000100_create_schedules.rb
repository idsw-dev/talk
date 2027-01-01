class CreateSchedules < ActiveRecord::Migration[8.1]
  def up
    create_table :schedules do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :name, null: false
      t.timestamps
    end
    add_reference :schedule_rails, :schedule, foreign_key: true

    Conference.find_each do |conference|
      schedule = conference.schedules.create!(name: "Main schedule")
      conference.schedule_rails.update_all(schedule_id: schedule.id)
    end
    change_column_null :schedule_rails, :schedule_id, false
  end

  def down
    remove_reference :schedule_rails, :schedule, foreign_key: true
    drop_table :schedules
  end
end
