# Meta Conversions API (CAPI) of the account: token, data terms, test code and
# the on/off switch. Administrators only. The token is write-only: the answer
# says whether one is saved, never what it is.
#
# PATCH { meta_connection: { token: '...', accept_terms: true, enabled: true } }
# POST check_token  -> asks Meta which permissions the token has, and whether the
#                      Instagram login of the account reads the ads
# POST test_event { inbox_id } -> sends one test event with a made-up click
class Api::V1::Accounts::Crm::MetaConnectionsController < Api::V1::Accounts::BaseController
  before_action :fetch_connection

  def show; end

  def update
    apply_params
    return render_errors unless @connection.save

    check_saved_token if @connection.saved_change_to_access_token? && @connection.token_configured?
    render :show
  end

  def check_token
    login = Crm::AdSpend::InstagramLogin.new(Current.account, connection: @connection)
    return render_message(CrmMetaConnection.error_text(:token_required)) unless @connection.token_configured? || login.available?

    check_saved_token if @connection.token_configured?
    login.check
    render :show
  end

  def test_event
    dataset = CrmMetaDataset.find_or_initialize_by(account_id: Current.account.id, inbox: test_inbox)
    @test_outcome = MetaCapi::TestEvent.new(connection: @connection, dataset: dataset).perform
    render :show
  end

  private

  def fetch_connection
    @connection = CrmMetaConnection.for(Current.account)
    authorize @connection
  end

  # A token that works again resumes the ad spend right away (only the ad accounts already chosen).
  def check_saved_token
    MetaCapi::TokenCheck.new(@connection).perform
    return unless @connection.pasted_token_reads_ads? && AccountModules.enabled?(Current.account, 'crm_ads')

    Crm::AdSpend::SyncAllJob.enqueue_for(Current.account.id, platform: 'meta')
  end

  def connection_params
    params.require(:meta_connection).permit(:enabled, :token, :remove_token, :test_event_code, :test_mode, :ldu_enabled,
                                            :currency, :accept_terms)
  end

  def apply_params
    attrs = connection_params
    @connection.assign_attributes(attrs.slice(:enabled, :test_event_code, :test_mode, :ldu_enabled, :currency))
    @connection.token = attrs[:token] if attrs[:token].present?
    if boolean(attrs[:remove_token])
      @connection.token = nil
      @connection.enabled = false
    end
    @connection.accept_terms!(Current.user) if boolean(attrs[:accept_terms])
  end

  def test_inbox
    Current.account.inboxes.find(params.require(:inbox_id))
  end

  def boolean(value)
    ActiveModel::Type::Boolean.new.cast(value)
  end

  def render_message(message)
    render json: { message: message }, status: :unprocessable_entity
  end

  def render_errors
    render json: { message: @connection.errors.map(&:message).uniq.join(' '), attributes: @connection.errors.attribute_names },
           status: :unprocessable_entity
  end
end
