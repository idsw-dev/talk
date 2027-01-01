class ApiKeysController < ApplicationController
  def index
    load_api_keys
  end

  def create
    raw_token, api_key = ApiKey.issue!(
      user: current_user,
      conference: current_conference,
      access_level: access_level,
      name: params[:name].to_s.strip.presence || "API key"
    )
    AuditLog.record(
      action: "api_key.created",
      actor: current_user,
      target: api_key,
      conference: current_conference,
      request: request,
      metadata: { access_level: access_level, expires_at: api_key.expires_at }
    )
    load_api_keys
    @new_api_key = raw_token
    render :index, status: :created
  rescue ActiveRecord::RecordInvalid => error
    redirect_to api_keys_path_for_access_level, alert: error.record.errors.full_messages.to_sentence
  end

  def destroy
    api_key = current_user.api_keys.find_by!(
      id: params[:id],
      conference: current_conference,
      access_level: access_level
    )
    api_key.revoke!
    AuditLog.record(
      action: "api_key.revoked",
      actor: current_user,
      target: api_key,
      conference: current_conference,
      request: request,
      metadata: { access_level: access_level }
    )
    redirect_to api_keys_path_for_access_level, notice: "API key revoked."
  end

  private

  def load_api_keys
    @api_keys = current_user.api_keys
      .where(conference: current_conference, access_level: access_level)
      .order(created_at: :desc)
  end

  def api_keys_path_for_access_level
    public_send("#{access_level}_api_keys_path")
  end

  def access_level
    raise NotImplementedError
  end
end
