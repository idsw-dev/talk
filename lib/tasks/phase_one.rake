namespace :phase_one do
  namespace :maintenance do
    desc "Delete used or expired login tokens older than KEEP_DAYS, default 7"
    task prune_login_tokens: :environment do
      keep_days = ENV.fetch("KEEP_DAYS", 7).to_i
      deleted = LoginToken.prune_expired_and_used!(older_than: keep_days.days.ago)
      puts "Deleted #{deleted} login tokens."
    end

    desc "Delete revoked or expired sessions older than KEEP_DAYS, default 30"
    task prune_sessions: :environment do
      keep_days = ENV.fetch("KEEP_DAYS", 30).to_i
      deleted = UserSession.prune_expired_and_revoked!(older_than: keep_days.days.ago)
      puts "Deleted #{deleted} sessions."
    end

    desc "Report failed email deliveries from the last SINCE_DAYS days, default 7"
    task report_email_failures: :environment do
      since_days = ENV.fetch("SINCE_DAYS", 7).to_i
      deliveries = EmailDelivery.where(status: "failed").where("created_at >= ?", since_days.days.ago).order(created_at: :desc)

      puts "#{deliveries.count} failed email deliveries since #{since_days} days ago."
      deliveries.limit(25).each do |delivery|
        puts "##{delivery.id} #{delivery.template_key} -> #{delivery.recipient_email}: #{delivery.error_message}"
      end
    end

    desc "Check configured SQLite database files for the current Rails environment"
    task check_sqlite_databases: :environment do
      configs = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env)
      configs.each do |config|
        database = config.configuration_hash[:database].to_s
        next unless database.end_with?(".sqlite3")

        path = Rails.root.join(database)
        if File.exist?(path)
          puts "#{config.name}: present at #{path} (#{File.size(path)} bytes)"
        else
          puts "#{config.name}: missing at #{path}"
        end
      end
    end
  end
end
