class PasskeyRecovery
  def self.start!(user:, conference: Conference.current)
    raw_token = nil
    link = nil
    ActiveRecord::Base.transaction do
      user.passkey_credentials.delete_all
      user.user_sessions.active.update_all(revoked_at: Time.current, updated_at: Time.current)
      raw_token, link = PasskeyEnrollmentLink.issue!(user: user, purpose: "recovery")
    end
    AuditLog.record(action: "passkey.recovery_started", target: user, conference: conference)
    SecurityNotification.enqueue!(user: user, event: "Passkey recovery started", conference: conference)
    [ raw_token, link ]
  end
end
