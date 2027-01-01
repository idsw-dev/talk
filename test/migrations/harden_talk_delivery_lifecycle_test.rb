require "test_helper"
require "open3"

class HardenTalkDeliveryLifecycleMigrationTest < ActiveSupport::TestCase
  test "upgrade accepts existing repeated non-decision deliveries" do
    script = <<~RUBY
      ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
      ActiveRecord::Schema.define do
        create_table :email_deliveries do |table|
          table.string :deliverable_type
          table.integer :deliverable_id
          table.string :template_key
          table.string :status
        end
        create_table :talk_invitations do |table|
          table.integer :proposal_id
          table.datetime :delivered_at
          table.datetime :confirmed_at
          table.datetime :invalidated_at
        end
      end
      2.times do
        ActiveRecord::Base.connection.execute("INSERT INTO email_deliveries (deliverable_type, deliverable_id, template_key, status) VALUES ('Proposal', 179, 'organizer_submission_updated', 'sent')")
      end
      load Rails.root.join("db/migrate/20261011000300_harden_talk_delivery_lifecycle.rb")
      HardenTalkDeliveryLifecycle.new.migrate(:up)
      puts "migration succeeded"
    RUBY

    output, status = Open3.capture2e({ "RAILS_ENV" => "test" }, "bin/rails", "runner", script)

    assert status.success?, output
    assert_includes output, "migration succeeded"
  end
end
