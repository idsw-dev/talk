class PublicCfpsController < ApplicationController
  def show
    @conference = Conference.find_by!(slug: params[:slug])
    @cfp_setting = @conference.cfp_setting
    @tracks = @conference.tracks.active
    @formats = @conference.session_formats.active
    @levels = @conference.audience_levels.active
    @cfp_status_message = cfp_status_message
    @submitted_proposal_count = @conference.proposals.submitted.count
    @submission_chart = submission_chart
  end

  private

  def cfp_status_message
    return "This CFP is not published yet." unless @conference.published?
    return "This CFP opens #{helpers.l(@cfp_setting.opens_at, format: :long)}." if @cfp_setting&.opens_at.present? && @cfp_setting.opens_at.future?
    return "This CFP closed #{helpers.l(@cfp_setting.closes_at, format: :long)}." if @cfp_setting&.closes_at.present? && @cfp_setting.closes_at.past?

    nil
  end

  def submission_chart
    zone = ActiveSupport::TimeZone[@conference.timezone] || Time.zone
    timestamps = @conference.proposals.submitted.where.not(submitted_at: nil).pluck(:submitted_at)
    counts = timestamps.each_with_object(Hash.new(0)) do |timestamp, daily_counts|
      daily_counts[timestamp.in_time_zone(zone).to_date] += 1
    end

    today = Time.current.in_time_zone(zone).to_date
    start_date = counts.keys.min || today
    days = (start_date..today).map { |date| { date: date, count: counts[date] } }

    {
      days: days,
      maximum: [ counts.values.max.to_i, 1 ].max
    }
  end
end
