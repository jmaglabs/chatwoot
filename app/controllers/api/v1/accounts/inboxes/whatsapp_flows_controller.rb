# Flows of one WhatsApp Cloud API inbox, used by the "Flows do WhatsApp" screen
# of the account. Administrators only:
# list the Flows copied from Meta, sync them, create or clone a Flow, upload its
# Flow JSON, publish, deprecate or delete it and choose which answers are
# copied to the contact. Publish and deprecate cannot be undone on Meta; the
# screen asks for confirmation before calling them.
# Publishing is refused here too while the Flow has validation errors, and
# deleting a Flow turns off the lead rules that use it.
class Api::V1::Accounts::Inboxes::WhatsappFlowsController < Api::V1::Accounts::BaseController
  requires_account_module :whatsapp_flows
  before_action :fetch_inbox
  before_action :fetch_flow, except: [:index, :sync, :create]

  # Nothing changed here when Meta refused the action (the draft stays; pages
  # sent with upload_json stay saved here, marked as not sent). The text is
  # already in the user's language; a refused token links to the inbox. The
  # Flow as saved here goes along, so the screen shows pages not sent yet.
  rescue_from Whatsapp::Flows::ApiClient::Error do |error|
    render json: { error: error.message, error_kind: error.kind, inbox_id: @inbox&.id, flow: current_flow_payload }.compact,
           status: :unprocessable_entity
  end

  def index
    render json: list_payload(flows.ordered)
  end

  def sync
    render json: list_payload(sync_service.perform)
  end

  def create
    error_key, error_options = create_error
    return render_error(error_key, **error_options.to_h) if error_key

    created = client.create_flow(name: new_flow_name, categories: new_flow_categories, clone_flow_id: clone_source&.flow_id)
    return render_error('create_failed') if created['id'].blank?

    flow = refreshed(created['id'])
    render json: flow_payload(flow).merge(validation_errors: validation_errors_from(created, flow))
  end

  # `source=local` reads only the copy saved here (Flow screen preview, no call
  # to Meta). Pages Meta has not accepted yet come from here too, so the editor
  # opens them again; otherwise Meta is read and the copy here is refreshed.
  def flow_json
    return render_local_flow_json if params[:source] == 'local' || @flow.pages_pending?

    json = client.flow_json(@flow.flow_id)
    text = json ? JSON.pretty_generate(json) : nil
    @flow.update_columns(flow_json: text, flow_json_pending: false) if text && text != @flow.flow_json # rubocop:disable Rails/SkipsModelValidations
    render json: { flow_json: text, pending: false }
  end

  # The Flow JSON is sent as text (pasted or read from a file by the browser).
  def upload_json
    return render_error('flow_not_draft') unless @flow.draft?

    text = params[:flow_json].to_s
    return render_error('flow_json_required') if text.blank?
    return render_error('flow_json_too_large') if text.bytesize > Whatsapp::Flows::ApiClient::MAX_FLOW_JSON_BYTES
    return if invalid_json?(text)

    # Saved here first: when Meta refuses it, the pages are not lost.
    @flow.update_columns(flow_json: JSON.pretty_generate(JSON.parse(text)), flow_json_pending: true) # rubocop:disable Rails/SkipsModelValidations
    uploaded = client.upload_flow_json(@flow.flow_id, text)
    @flow.update_columns(flow_json_pending: false) # rubocop:disable Rails/SkipsModelValidations
    @flow.tell_change(:flow_json)
    flow = refreshed(@flow.flow_id)
    render json: flow_payload(flow).merge(validation_errors: validation_errors_from(uploaded, flow))
  end

  # Read again first, so the check uses the newest errors from Meta (the JSON may
  # have been changed at Meta); the saved copy is used when that fails.
  def publish
    return render_error('flow_not_draft') unless @flow.draft?
    return render_error('flow_pages_pending') if @flow.pages_pending?

    @flow = refreshed(@flow.flow_id)
    return render_error('flow_not_draft') unless @flow.draft?
    return render_error('flow_has_errors', count: @flow.validation_errors.size) if @flow.validation_errors.present?

    client.publish(@flow.flow_id)
    @flow.tell_change(:status)
    render json: flow_payload(refreshed(@flow.flow_id, status: 'PUBLISHED'))
  end

  def deprecate
    return render_error('flow_not_deprecatable') unless @flow.deprecatable?

    client.deprecate(@flow.flow_id)
    @flow.tell_change(:status)
    # Before reading it again: Meta's webhook about it can arrive meanwhile.
    @flow.update_columns(status: 'DEPRECATED') # rubocop:disable Rails/SkipsModelValidations
    render json: flow_payload(refreshed(@flow.flow_id, status: 'DEPRECATED'))
  end

  def update
    @flow.update!(contact_mapping: contact_mapping_params)
    render json: flow_payload(@flow)
  end

  # `status` is the one shown in the confirmation (a draft when absent): a Flow
  # published meanwhile is never deprecated by who confirmed deleting a draft.
  def destroy
    confirmed_status = params[:status].presence || 'DRAFT'
    return render_status_changed if WhatsappFlow.removal_effect(confirmed_status) != WhatsappFlow.removal_effect(@flow.status)

    turned_off = Whatsapp::Flows::RemoveService.new(flow: @flow, client: client).perform
    # The browser keeps a copy of the inboxes, with the Flows whose templates are hidden.
    @inbox.update_account_cache
    render json: { deactivated_lead_rules: turned_off }
  end

  private

  def current_flow_payload
    flow_payload(@flow.reload) if @flow&.persisted?
  rescue ActiveRecord::RecordNotFound
    nil
  end

  def render_local_flow_json
    render json: { flow_json: @flow.flow_json, pending: @flow.pages_pending? }
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    @channel = @inbox.channel
    return if @channel.is_a?(Channel::Whatsapp) && @channel.provider == 'whatsapp_cloud'

    render json: { error: I18n.t('whatsapp_flows.errors.not_cloud_inbox') }, status: :unprocessable_entity
  end

  def fetch_flow
    @flow = flows.find(params[:id])
  end

  def flows
    WhatsappFlow.visible.where(inbox_id: @inbox.id)
  end

  def client
    @client ||= Whatsapp::Flows::ApiClient.new(@channel)
  end

  def sync_service
    @sync_service ||= Whatsapp::Flows::SyncService.new(@inbox)
  end

  # Copies the Flow again from Meta. The action already worked there, so when
  # reading it back fails the known status is kept instead of an error.
  def refreshed(meta_flow_id, status: nil)
    sync_service.refresh(meta_flow_id) || known_flow(meta_flow_id, status)
  rescue Whatsapp::Flows::ApiClient::Error => e
    Rails.logger.info("[WHATSAPP_FLOWS] refresh skipped flow=#{meta_flow_id}: #{e.message}")
    known_flow(meta_flow_id, status)
  end

  def known_flow(meta_flow_id, status)
    flow = flows.find_or_initialize_by(flow_id: meta_flow_id.to_s)
    flow.assign_attributes(account_id: @inbox.account_id, name: flow.name.presence || params[:name].presence || meta_flow_id.to_s)
    flow.categories = Array(params[:categories]).map(&:to_s) if flow.new_record?
    flow.status = status if status
    flow.save!(validate: false)
    flow
  end

  # The answer of the action is the newest list of errors; the copied Flow is
  # used when Meta sends none.
  def validation_errors_from(response, flow)
    errors = Whatsapp::Flows::SyncService.validation_errors(response['validation_errors'])
    errors.presence || flow.validation_errors
  end

  # Caught here so the administrator sees the line and column right away.
  def invalid_json?(text)
    JSON.parse(text)
    false
  rescue JSON::ParserError => e
    render json: { error: I18n.t('whatsapp_flows.errors.flow_json_invalid'), details: e.message.truncate(300) },
           status: :unprocessable_entity
    true
  end

  def render_error(key, **)
    render json: { error: I18n.t("whatsapp_flows.errors.#{key}", **) }, status: :unprocessable_entity
  end

  def render_status_changed
    render json: { error: I18n.t('whatsapp_flows.errors.flow_status_changed'), error_kind: 'status_changed', flow: flow_payload(@flow) },
           status: :unprocessable_entity
  end

  def new_flow_name
    params[:name].to_s.strip
  end

  def new_flow_categories
    Array(params[:categories]).map(&:to_s).uniq
  end

  def clone_source
    return if params[:clone_flow_id].blank?

    @clone_source ||= flows.find_by(id: params[:clone_flow_id])
  end

  def create_error
    return ['name_required'] if new_flow_name.blank?
    return ['name_too_long', { max: WhatsappFlow::MAX_NAME_LENGTH }] if new_flow_name.length > WhatsappFlow::MAX_NAME_LENGTH
    return ['categories_invalid'] if new_flow_categories.empty? || (new_flow_categories - WhatsappFlow::CATEGORIES).any?

    ['flow_not_found'] if params[:clone_flow_id].present? && clone_source.nil?
  end

  # Only fields the Flow has; empty choices are dropped.
  def contact_mapping_params
    raw = params[:contact_mapping]
    raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    mapping = raw.to_h.transform_keys(&:to_s).transform_values(&:to_s).compact_blank
    mapping = mapping.slice(*@flow.field_keys) if @flow.field_keys.any?
    mapping.first(100).to_h
  end

  def flow_payload(flow)
    flow.admin_payload
  end

  def list_payload(records)
    records = records.to_a
    ActiveRecord::Associations::Preloader.new(records: records, associations: :lead_rules).call
    {
      payload: records.map { |flow| flow_payload(flow) },
      synced_at: WhatsappFlow.where(inbox_id: @inbox.id).maximum(:synced_at)&.to_i
    }
  end
end
