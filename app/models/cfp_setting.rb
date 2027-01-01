class CfpSetting < ApplicationRecord
  belongs_to :conference

  validates :closes_at, comparison: { greater_than: :opens_at }, allow_blank: true, if: -> { opens_at.present? }
  validates :edit_deadline_at, comparison: { greater_than_or_equal_to: :closes_at }, allow_blank: true, if: -> { closes_at.present? }

  def open?
    published_at.present? && (opens_at.blank? || opens_at <= Time.current) && (closes_at.blank? || closes_at >= Time.current)
  end
end
