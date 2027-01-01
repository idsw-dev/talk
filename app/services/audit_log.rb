class AuditLog
  TRUNCATION_LIMIT = 4_000
  REDACTED_KEYS = /token|secret|password|api_key|credential/i
  class WriteFailed < StandardError; end

  def self.record(action:, actor: nil, target: nil, conference: nil, request: nil, metadata: {}, before_snapshot: nil, after_snapshot: nil)
    record!(
      action: action,
      actor: actor,
      target: target,
      conference: conference,
      request: request,
      metadata: metadata,
      before_snapshot: before_snapshot,
      after_snapshot: after_snapshot
    )
  rescue WriteFailed
    Rails.logger.warn("Audit event failed for #{action}")
    nil
  end

  def self.record!(action:, actor: nil, target: nil, conference: nil, request: nil, metadata: {}, before_snapshot: nil, after_snapshot: nil, complete: false)
    new(
      action: action,
      actor: actor,
      target: target,
      conference: conference,
      request: request,
      metadata: metadata,
      before_snapshot: before_snapshot,
      after_snapshot: after_snapshot,
      complete: complete
    ).record
  rescue ActiveRecord::ActiveRecordError
    raise WriteFailed, "Audit event failed for #{action}"
  end

  def initialize(action:, actor:, target:, conference:, request:, metadata:, before_snapshot:, after_snapshot:, complete:)
    @action = action
    @actor = actor
    @target = target
    @conference = conference
    @request = request
    @metadata = metadata
    @before_snapshot = before_snapshot
    @after_snapshot = after_snapshot
    @complete = complete
    @truncated = false
  end

  def record
    AuditEvent.create!(
      actor_type: actor&.class&.name,
      actor_id: actor&.id,
      action: action,
      target_type: target&.class&.name,
      target_id: target&.id,
      conference_id: conference&.id || inferred_conference_id,
      request_id: request&.request_id,
      session_id: request&.session&.id,
      ip_address: request&.remote_ip,
      user_agent: request&.user_agent,
      metadata_json: normalize(metadata),
      before_snapshot_json: normalize(before_snapshot),
      after_snapshot_json: normalize(after_snapshot),
      snapshot_truncated: truncated,
      created_at: Time.current
    )
  end

  private

  attr_reader :action, :actor, :target, :conference, :request, :metadata, :before_snapshot, :after_snapshot, :complete, :truncated

  def inferred_conference_id
    target.conference_id if target&.respond_to?(:conference_id)
  end

  def normalize(value)
    case value
    when nil
      nil
    when ActiveRecord::Base
      normalize(value.attributes)
    when Hash
      value.to_h.transform_keys(&:to_s).to_h do |key, nested_value|
        [ key, REDACTED_KEYS.match?(key) ? "[REDACTED]" : normalize(nested_value) ]
      end
    when Array
      value.map { |nested_value| normalize(nested_value) }
    when String
      complete ? value : truncate(value)
    else
      value
    end
  end

  def truncate(value)
    return value if value.length <= TRUNCATION_LIMIT

    @truncated = true
    "#{value.first(TRUNCATION_LIMIT)}...[truncated #{value.length - TRUNCATION_LIMIT} chars]"
  end
end
