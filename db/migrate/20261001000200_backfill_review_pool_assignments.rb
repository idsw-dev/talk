class BackfillReviewPoolAssignments < ActiveRecord::Migration[8.0]
  def up
    Conference.find_each do |conference|
      ReviewPoolProvisioner.for_conference!(conference: conference)
    end
  end

  def down
    # Assignments may contain review work after deployment and must not be removed.
  end
end
