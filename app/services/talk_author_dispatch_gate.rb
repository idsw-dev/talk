require "fileutils"

# The application and its workers share one SQLite storage volume. A kernel
# lock serializes decisions and rejection dispatch for one conference/owner,
# without holding a database write transaction during the provider request.
# Process exit releases the lock, including a killed or paused claim owner.
class TalkAuthorDispatchGate
  class Busy < StandardError; end

  def self.synchronize(proposal)
    database = ActiveRecord::Base.connection_db_config.database
    directory = Rails.root.join("storage", "talk-author-locks", Digest::SHA256.hexdigest(database))
    FileUtils.mkdir_p(directory)
    owner_id = proposal.speaker_profile.user_id.to_i
    File.open(File.join(directory, "#{proposal.conference_id.to_i}-#{owner_id}.lock"), File::RDWR | File::CREAT, 0o600) do |file|
      unless file.flock(File::LOCK_EX | File::LOCK_NB)
        raise Busy, "Email dispatch or a decision save is in progress for this author. Try again."
      end
      begin
        yield
      ensure
        file.flock(File::LOCK_UN)
      end
    end
  end
end
