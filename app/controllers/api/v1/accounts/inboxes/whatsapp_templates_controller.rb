# "Novo modelo" of Settings › WhatsApp templates (JMAG Labs fork): creates, edits and deletes message templates of
# a WhatsApp Cloud API inbox at Meta. Administrators and the roles with template_manage, in the inboxes they are in.
#
#   POST   /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_templates       create (multipart when a sample goes)
#   PATCH  /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_templates/:id   edit (approved, rejected or paused)
#   DELETE /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_templates/:id   delete (the screen confirms first)
#
# `template` is the form (a JSON text in multipart requests); `header_sample` is the sample file of a media header.
# Meta reviews the template; its answer arrives by the message_template_status_update webhook and by the sync.
class Api::V1::Accounts::Inboxes::WhatsappTemplatesController < Api::V1::Accounts::BaseController
  EDITABLE_STATUSES = %w[APPROVED REJECTED PAUSED].freeze
  SAMPLE_TYPES = {
    'IMAGE' => { types: %w[image/jpeg image/png], max_mb: 5 },
    'VIDEO' => { types: %w[video/mp4], max_mb: 16 },
    'DOCUMENT' => { types: %w[application/pdf], max_mb: 16 }
  }.freeze

  before_action :fetch_inbox
  before_action :fetch_template, only: [:update, :destroy]

  rescue_from Whatsapp::Templates::ApiClient::Error do |error|
    render json: { error: error.message, error_kind: error.kind, inbox_id: @inbox&.id }.compact, status: :unprocessable_entity
  end

  def create
    return render_duplicate_name if local_copy.taken?(form_params['name'], form_params['language'])

    builder = build_form
    return render_form_errors(builder) unless builder.valid?

    result = client.create(builder.payload)
    return render_error('create_failed') if result['id'].blank?

    template = stored_template(builder, result)
    local_copy.add(template)
    local_copy.sync_later
    log('create', template)
    render json: { template: template }
  end

  def update
    return render_error('not_editable') unless EDITABLE_STATUSES.include?(@template['status'].to_s.upcase)
    return render_error('not_supported') unless Whatsapp::Templates::FormSupport.covers?(@template)

    builder = build_form(editing: @template)
    return render_error('category_locked') if category_locked?(builder)
    return render_form_errors(builder) unless builder.valid?

    send_update(builder)
    local_copy.replace(@template['id']) { |item| edited_template(item, builder) }
    template = local_copy.find(@template['id'])
    local_copy.sync_later
    log('update', template)
    render json: { template: template }
  end

  def destroy
    client.delete(name: @template['name'], template_id: @template['id'])
    local_copy.remove(@template['id'])
    local_copy.sync_later
    log('destroy', @template)
    head :ok
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :manage_templates?
    @channel = @inbox.channel
    return if @channel.is_a?(Channel::Whatsapp) && @channel.provider == 'whatsapp_cloud'

    render json: { error: I18n.t('whatsapp_templates.errors.not_cloud_inbox') }, status: :unprocessable_entity
  end

  def fetch_template
    @template = local_copy.find(params[:id])
    render json: { error: I18n.t('whatsapp_templates.errors.not_found') }, status: :not_found if @template.nil?
  end

  # The sample goes to Meta only when the rest of the form is fine, so a refused form uploads nothing.
  def build_form(editing: nil)
    form = form_params
    form['category'] = editing['category'] if editing && approved?(editing) && form['category'].blank?
    draft = Whatsapp::Templates::FormBuilder.new(form, header_handle: 'pending', editing: editing)
    return draft unless draft.valid? && draft.media_header? && !draft.authentication?

    Whatsapp::Templates::FormBuilder.new(form, header_handle: uploaded_sample(draft.header_format), editing: editing)
  end

  def form_params
    raw = params[:template]
    parsed = raw.is_a?(String) ? JSON.parse(raw) : raw.try(:to_unsafe_h)
    parsed.is_a?(Hash) ? parsed.deep_stringify_keys : {}
  rescue JSON::ParserError
    {}
  end

  def uploaded_sample(format)
    file = params[:header_sample]
    return if file.blank? || !file.respond_to?(:read)

    check_sample!(file, format)
    client.upload_sample(file.read, file.content_type, sample_file_name(file, format))
  end

  def check_sample!(file, format)
    rule = SAMPLE_TYPES[format]
    unless rule[:types].include?(file.content_type)
      raise Whatsapp::Templates::ApiClient::Error.new(I18n.t("whatsapp_templates.errors.sample_type_#{format.downcase}"), kind: :sample)
    end
    return if file.size <= rule[:max_mb].megabytes

    raise Whatsapp::Templates::ApiClient::Error.new(I18n.t('whatsapp_templates.errors.sample_size', count: rule[:max_mb]), kind: :sample)
  end

  def sample_file_name(file, format)
    extension = { 'image/png' => 'png', 'image/jpeg' => 'jpg', 'video/mp4' => 'mp4', 'application/pdf' => 'pdf' }[file.content_type]
    "sample-#{format.downcase}.#{extension}"
  end

  # An authentication template has other fields, so it never changes to (or from) the other categories.
  def category_locked?(builder)
    current = @template['category'].to_s.upcase
    return false if builder.category == current

    approved?(@template) || [builder.category, current].include?('AUTHENTICATION')
  end

  def approved?(template)
    template['status'].to_s.casecmp?('APPROVED')
  end

  def send_update(builder)
    return client.upsert_authentication(builder.payload) if builder.authentication?

    client.update(@template['id'], components: builder.components, category: approved?(@template) ? nil : builder.category)
  end

  def stored_template(builder, result)
    {
      'id' => result['id'].to_s,
      'name' => builder.name,
      'language' => builder.language,
      'category' => result['category'].presence || builder.category,
      'status' => result['status'].presence || 'PENDING',
      'parameter_format' => 'POSITIONAL',
      'components' => local_components(builder)
    }
  end

  def edited_template(item, builder)
    item.except('rejected_reason').merge('status' => 'PENDING', 'category' => builder.category, 'components' => local_components(builder))
  end

  # The media handle is not a link the screen can show; Meta's copy (with a link) comes with the sync.
  def local_components(builder)
    builder.components.map do |component|
      component = component.deep_stringify_keys
      component['example'] = component['example'].except('header_handle') if component['type'] == 'HEADER' && component['example']
      component.compact.reject { |key, value| key == 'example' && value.blank? }
    end
  end

  def render_form_errors(builder)
    render json: { error: builder.errors.first[:message], errors: builder.errors }, status: :unprocessable_entity
  end

  # Same shape as the form errors, so the screen shows it under the name.
  def render_duplicate_name
    message = I18n.t('whatsapp_templates.errors.duplicate_name')
    render json: { error: message, errors: [{ field: 'name', message: message }] }, status: :unprocessable_entity
  end

  def render_error(key)
    render json: { error: I18n.t("whatsapp_templates.errors.#{key}") }, status: :unprocessable_entity
  end

  def log(action, template)
    AuditLogs::Recorder.whatsapp_template(@inbox, audit_actor, request.remote_ip, action: action, template: template)
    Rails.logger.info("[WHATSAPP TEMPLATES] #{action} inbox_id=#{@inbox.id} user_id=#{Current.user&.id} template_id=#{template&.dig('id')}")
  end

  def client
    @client ||= Whatsapp::Templates::ApiClient.new(@channel)
  end

  def local_copy
    @local_copy ||= Whatsapp::Templates::LocalCopy.new(@channel)
  end
end
