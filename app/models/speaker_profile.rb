class SpeakerProfile < ApplicationRecord
  belongs_to :user
  has_many :proposals, dependent: :destroy

  validates :name, presence: true
  validates :website_url, :social_url, format: URI::DEFAULT_PARSER.make_regexp(%w[http https]), allow_blank: true

  def complete_for_submission?
    name.present? && bio.present? && location.present?
  end

  def missing_submission_fields
    {
      name: "Name",
      bio: "Bio",
      location: "Location or timezone"
    }.select { |field, _label| public_send(field).blank? }.values
  end
end
