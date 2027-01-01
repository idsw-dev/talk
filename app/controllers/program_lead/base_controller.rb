module ProgramLead
  class BaseController < ApplicationController
    before_action :require_program_lead!
  end
end
