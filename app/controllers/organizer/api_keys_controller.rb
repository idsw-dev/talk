module Organizer
  class ApiKeysController < ::ApiKeysController
    before_action :require_organizer!

    private

    def access_level
      "organizer"
    end
  end
end
