class Schedule < ApplicationRecord
  belongs_to :conference
  has_many :schedule_rails, dependent: :destroy

  validates :name, presence: true
end
