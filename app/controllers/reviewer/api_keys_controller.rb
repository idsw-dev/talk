module Reviewer
  class ApiKeysController < ::ApiKeysController
    before_action :require_review_access!

    private

    def access_level
      "reviewer"
    end
  end
end
