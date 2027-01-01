class ExpireTalkInvitationsJob < ApplicationJob
  queue_as :default

  def perform
    TalkInvitation.expire_due!
  end
end
