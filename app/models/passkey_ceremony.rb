class PasskeyCeremony < ApplicationRecord
  TTL = 5.minutes

  belongs_to :user
  belongs_to :user_session

  validates :operation, :challenge, :expires_at, presence: true

  scope :usable, -> { where(consumed_at: nil).where("expires_at > ?", Time.current) }
  scope :expired_or_consumed, -> { where("consumed_at IS NOT NULL OR expires_at <= ?", Time.current) }

  def usable?
    consumed_at.nil? && expires_at.future?
  end

  def consume!
    with_lock do
      raise PasskeyAuthentication::CeremonyUnavailable unless usable?

      update!(consumed_at: Time.current)
    end
  end

  def self.prune_expired_and_consumed!(older_than: 7.days.ago)
    expired_or_consumed.where("updated_at <= ?", older_than).delete_all
  end
end
