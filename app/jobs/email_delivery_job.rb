class EmailDeliveryJob < ApplicationJob
  queue_as :mailers

  retry_on StandardError, wait: :polynomially_longer, attempts: 5

  def perform(delivery)
    result = EmailDeliveryService.perform!(delivery)
    raise EmailDeliveryService::DeliveryError, result.error_message if result.failed?
  end
end
