class ProposalTag < ApplicationRecord
  belongs_to :conference
  has_many :proposal_taggings, dependent: :destroy
  has_many :proposals, through: :proposal_taggings

  validates :name, presence: true, uniqueness: { scope: :conference_id }

  scope :active, -> { where(active: true).order(:position, :name) }
end
