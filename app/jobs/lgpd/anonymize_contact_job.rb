# Anonymizes one contact asked by an administrator (Lgpd::AnonymizationRunner).
# A retry repeats only what is left: masking twice changes nothing.
class Lgpd::AnonymizeContactJob < ApplicationJob
  queue_as :low

  def perform(anonymization_id, ip = nil)
    anonymization = LgpdAnonymization.find_by(id: anonymization_id)
    return unless anonymization

    Lgpd::AnonymizationRunner.new(anonymization, ip: ip).perform
  end
end
