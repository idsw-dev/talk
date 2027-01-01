class AudienceLevel < ApplicationRecord
  belongs_to :conference

  validates :name, presence: true

  scope :active, -> { where(active: true).order(:position, :name) }
end
