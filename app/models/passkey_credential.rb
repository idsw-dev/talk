class PasskeyCredential < ApplicationRecord
  belongs_to :user

  serialize :transports_json, coder: JSON

  validates :name, :webauthn_id, :public_key, presence: true
  validates :webauthn_id, uniqueness: true
  validates :sign_count, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
