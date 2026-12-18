# Runs every hour (config/schedule.yml): converts what an image from before the dollar saved
# in reais during a deploy or a rollback. Almost always finds nothing.
class Crm::Ai::DollarConversionJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Crm::Ai::DollarConversion.perform
  end
end
