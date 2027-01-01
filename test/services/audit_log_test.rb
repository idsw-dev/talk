require "test_helper"

class AuditLogTest < ActiveSupport::TestCase
  setup do
    AuditEvent.delete_all
  end

  test "audit log redacts sensitive keys and truncates long snapshots" do
    AuditLog.record(
      action: "security.test",
      metadata: { token: "raw-token", safe: "visible" },
      before_snapshot: {
        api_key: "secret-key",
        body: "a" * 4_100
      }
    )

    event = AuditEvent.find_by!(action: "security.test")

    assert_equal "[REDACTED]", event.metadata_json["token"]
    assert_equal "visible", event.metadata_json["safe"]
    assert_equal "[REDACTED]", event.before_snapshot_json["api_key"]
    assert event.snapshot_truncated?
    assert_includes event.before_snapshot_json["body"], "[truncated 100 chars]"
  end
end
