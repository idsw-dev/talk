module Organizer
  class BaseController < ApplicationController
    before_action :require_organizer!
  end
end
