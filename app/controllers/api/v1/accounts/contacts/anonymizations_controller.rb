# Anonymize a contact (LGPD), from the contact page. Administrators only.
#
# GET  → what will change (counts), open conversations and the last run, if any.
# POST { reason, confirmation } → starts the work in the background (202).
#   confirmation must be the contact name, as shown on the page (case and extra
#   spaces do not count). Blocked while the contact has an open conversation.
class Api::V1::Accounts::Contacts::AnonymizationsController < Api::V1::Accounts::Contacts::BaseController
  before_action { authorize :lgpd, :manage? }
  before_action :fetch_anonymization

  def show
    render json: payload
  end

  def create
    error = validation_error
    return render json: { error: error[0], message: I18n.t("lgpd.errors.#{error[0]}") }, status: error[1] if error

    @anonymization ||= LgpdAnonymization.new(account_id: Current.account.id, contact_id: @contact.id)
    @anonymization.update!(source: 'manual', status: 'pending', reason: reason, requested_by: Current.user, counts: {},
                           error_code: nil, started_at: nil, finished_at: nil)
    Lgpd::AnonymizeContactJob.perform_later(@anonymization.id, request.remote_ip)
    render json: payload, status: :accepted
  end

  private

  def fetch_anonymization
    @anonymization = LgpdAnonymization.find_by(account_id: Current.account.id, contact_id: @contact.id)
  end

  def payload
    { anonymization: @anonymization&.as_payload, preview: (Lgpd::AnonymizationPreview.new(@contact).to_h unless done?),
      contact_name: @contact.name }
  end

  def done?
    @anonymization&.status == 'done'
  end

  def running?
    @anonymization.present? && @anonymization.active? && !@anonymization.restartable?
  end

  def reason
    params[:reason].to_s.squish.first(LgpdAnonymization::MAX_REASON_LENGTH)
  end

  def normalized(value)
    value.to_s.unicode_normalize(:nfc).squish.downcase
  end

  def validation_error
    return ['already_anonymized', :conflict] if done?
    return ['in_progress', :conflict] if running?
    return ['reason_required', :unprocessable_entity] if reason.blank?
    return ['confirmation_mismatch', :unprocessable_entity] if normalized(params[:confirmation]) != normalized(@contact.name)
    return ['open_conversations', :unprocessable_entity] if Lgpd::AnonymizationPreview.new(@contact).open_conversations.positive?

    nil
  end
end
