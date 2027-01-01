class TalkInvitationsController < ApplicationController
  def show
    @invitation = TalkInvitation.find_by_token(params[:token])
    if @invitation&.displayable?
      render :show
    elsif @invitation&.delivered_at.present?
      render :unavailable, status: :gone
    else
      render :invalid, status: :not_found
    end
  end

  def create
    decision = params.require(:response)
    raise ActionController::BadRequest, "Invalid invitation response" unless decision.in?(%w[accepted rejected])

    invitation = TalkInvitation.find_by_token(params[:token])
    if invitation&.respond!(decision)
      redirect_to talk_invitation_path(params[:token]), status: :see_other
    else
      render :invalid, status: :unprocessable_entity
    end
  end
end
