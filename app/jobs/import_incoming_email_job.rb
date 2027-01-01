class ImportIncomingEmailJob < ApplicationJob
  queue_as :mailers
  retry_on StandardError, wait: :polynomially_longer, attempts: 5

  def perform(id)
    email = IncomingEmail.find_by(id: id)
    IncomingEmailImporter.new(email).call if email
  end
end
