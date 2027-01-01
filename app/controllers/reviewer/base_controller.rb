module Reviewer
  class BaseController < ApplicationController
    before_action :require_review_access!
  end
end
