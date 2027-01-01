class HomeController < ApplicationController
  def show
    if current_conference
      redirect_to public_cfp_path(current_conference.slug)
    else
      render plain: "IDSW Talks is not configured yet.", status: :ok
    end
  end
end
