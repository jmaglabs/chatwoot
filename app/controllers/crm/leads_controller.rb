# Public address of a lead source: POST /crm/leads/:token
#
# Accepts JSON, url-encoded and multipart forms (files are ignored), up to
# 64 KB. Unknown token, inactive source or Leads module off: 404 with no body. Lead created:
# 201 { ok: true }.
#
# A lead the form fields of the source do not accept (a required field
# missing, a value that does not fit) gets 422 with what to fix, in the account
# language (pt-BR or English):
#   { ok: false, error: 'missing_required_fields', fields: ['nome'],
#     message: 'Faltam campos obrigatórios: nome.' }
# Only the form names are returned, which the form already has. Other errors
# get 422 { ok: false }. Nothing about the account or the funnel is returned,
# and the payload is never logged.
class Crm::LeadsController < ActionController::API
  class InvalidPayload < StandardError; end

  FIELD_ERRORS = %w[missing_contact_data missing_required_fields invalid_fields].freeze
  MAX_BODY_BYTES = 64.kilobytes
  TOKEN_FORMAT = /\A[a-zA-Z0-9]{24,64}\z/

  before_action :limit_body_size
  before_action :fetch_lead_source

  def create
    result = Crm::LeadSources::Intake.new(@lead_source, lead_payload, remote_ip: request.remote_ip).perform
    return render json: { ok: true }, status: :created if result.ok?

    render json: error_body(result), status: :unprocessable_entity
  rescue ActionDispatch::Http::Parameters::ParseError, InvalidPayload
    reject_invalid_payload
  end

  private

  def error_body(result)
    return { ok: false } unless FIELD_ERRORS.include?(result.error_code)

    { ok: false, error: result.error_code, message: result.error_message, fields: result.error_fields }
  end

  # Every value of this endpoint is personal data (and the path holds the token).
  # Rails would also write a JSON body it cannot parse to the debug log, so JSON
  # is parsed here, after the size and token checks.
  def process_action(*)
    request.set_header('action_dispatch.parameter_filter', [/.*/])
    request.set_header('action_dispatch.request.request_parameters', {}) if json_request?
    super
  end

  def json_request?
    request.content_mime_type&.symbol == :json
  end

  def limit_body_size
    length = request.content_length
    if length.nil?
      body = request.body
      length = body.read(MAX_BODY_BYTES + 1).to_s.bytesize
      body.rewind
    end
    head :content_too_large if length > MAX_BODY_BYTES
  end

  # The body is not parsed before the source is known.
  def fetch_lead_source
    token = request.get_header(LeadIntakePath::KEY)&.call.to_s
    @lead_source = CrmLeadSource.find_by(token: token, active: true) if token.match?(TOKEN_FORMAT)
    # Leads module off for the account: same 404 as an unknown token.
    @lead_source = nil if @lead_source && !AccountModules.enabled?(@lead_source.account, 'crm_leads')
    head :not_found if @lead_source.blank?
  end

  # Browsers send JSON as text/plain on "simple" cross-site requests
  # (fetch without preflight, navigator.sendBeacon).
  def plain_text_request?
    request.content_mime_type&.symbol == :text
  end

  def lead_payload
    payload = json_request? || plain_text_request? ? json_payload : request.request_parameters.to_h
    request.query_parameters.to_h.merge(payload).except('token')
  end

  def json_payload
    body = request.raw_post.to_s
    return {} if body.strip.empty?

    payload = ActiveSupport::JSON.decode(body)
    raise InvalidPayload unless payload.is_a?(Hash)

    payload
  rescue JSON::ParserError
    raise InvalidPayload
  end

  def reject_invalid_payload
    CrmLeadSourceEvent.create!(
      account_id: @lead_source.account_id, lead_source: @lead_source, status: :rejected, error_code: 'invalid_payload',
      remote_ip_hash: CrmLeadSourceEvent.hash_ip(request.remote_ip), created_at: Time.current
    )
    render json: { ok: false }, status: :unprocessable_entity
  end
end
