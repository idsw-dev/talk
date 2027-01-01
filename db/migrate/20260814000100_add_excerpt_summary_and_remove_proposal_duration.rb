class AddExcerptSummaryAndRemoveProposalDuration < ActiveRecord::Migration[8.1]
  def up
    add_column :proposals, :excerpt_summary, :string, limit: 160

    execute <<~SQL.squish
      UPDATE session_formats
      SET default_duration_minutes = (
        SELECT proposals.duration_minutes
        FROM proposals
        WHERE proposals.session_format_id = session_formats.id
          AND proposals.duration_minutes IS NOT NULL
        LIMIT 1
      )
      WHERE default_duration_minutes IS NULL
    SQL

    remove_column :proposals, :duration_minutes
  end

  def down
    add_column :proposals, :duration_minutes, :integer

    execute <<~SQL.squish
      UPDATE proposals
      SET duration_minutes = (
        SELECT session_formats.default_duration_minutes
        FROM session_formats
        WHERE session_formats.id = proposals.session_format_id
      )
    SQL

    remove_column :proposals, :excerpt_summary
  end
end
