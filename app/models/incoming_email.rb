class IncomingEmail < ApplicationRecord
  PROVIDER_ID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  belongs_to :conference
  has_many :incoming_email_reads, dependent: :destroy
  has_many :inbox_push_deliveries, dependent: :destroy
  has_many :inbox_replies, dependent: :destroy
  has_many_attached :attachments
  before_save :set_thread_key
  after_save :merge_thread_keys, if: -> { saved_change_to_thread_key? || saved_change_to_message_id? || saved_change_to_headers_json? }

  serialize :recipients_json, coder: JSON
  serialize :headers_json, coder: JSON
  serialize :attachment_metadata_json, coder: JSON

  validates :provider_email_id, presence: true, format: { with: PROVIDER_ID }
  validates :status, inclusion: { in: %w[pending imported failed] }
  validates :received_at, presence: true

  after_create_commit :enqueue_import
  after_update_commit :queue_notifications, if: -> { saved_change_to_imported_at? && imported_at? }

  scope :unread_by, ->(user) { where.not(id: IncomingEmailRead.where(user: user).select(:incoming_email_id)) }

  def conversation_key
    thread_key.presence || InboxEmailHeaders.new(self).thread_key
  end

  def conversation_messages
    scope = conference.incoming_emails
    key = conversation_key
    legacy_ids = scope.where(thread_key: nil).select(:id, :conference_id, :message_id, :headers_json, :provider_email_id, :thread_key).find_each.filter_map { |item| item.id if item.conversation_key == key }
    scope.where(thread_key: key).or(scope.where(id: legacy_ids + [ id ]))
  end

  def display_subject
    subject.presence || "(No subject)"
  end

  def read_by?(user)
    incoming_email_reads.exists?(user: user)
  end

  def queue_notifications
    return unless imported_at? && notify_organizers? && notifications_queued_at.nil?

    with_lock do
      return if notifications_queued_at?

      organizer_ids = conference.user_roles.where(role: %w[owner organizer]).select(:user_id)
      conference.organizer_push_subscriptions.where(user_id: organizer_ids).find_each do |subscription|
        next unless subscription.active_for_notifications?

        inbox_push_deliveries.find_or_create_by!(organizer_push_subscription: subscription)
      end
      update!(notifications_queued_at: Time.current)
    end
  rescue StandardError => error
    Rails.logger.warn("Inbox notification scheduling failed for email #{id}: #{error.class}")
  end

  private

  def set_thread_key
    if thread_key.blank? || will_save_change_to_message_id? || will_save_change_to_headers_json?
      self.thread_key = InboxEmailHeaders.new(self).thread_key
    end
  end

  # Merge provisional IDs in the same transaction as the imported headers. This
  # also repairs children imported before their parent and legacy backfill order.
  def merge_thread_keys
    message_ids = [ message_id_before_last_save, InboxEmailHeaders.new(self).message_id ].filter_map { |value| InboxEmailHeaders.valid_id(value) }
    aliases = ([ thread_key_before_last_save ] + message_ids.map { |value| Digest::SHA256.hexdigest(value) }).compact.uniq - [ thread_key ]
    return if aliases.empty?

    conference.incoming_emails.where(thread_key: aliases).update_all(thread_key: thread_key)
    InboxReply.where(incoming_email_id: conference.incoming_emails.select(:id), thread_key: aliases).update_all(thread_key: thread_key)
  end

  def enqueue_import
    ImportIncomingEmailJob.perform_later(id)
  rescue StandardError => error
    Rails.logger.warn("Inbox import scheduling failed for email #{id}: #{error.class}")
  end
end
