# == Schema Information
#
# Table name: crm_ai_tools
#
#  id               :bigint           not null, primary key
#  auth_header_name :string(80)
#  auth_type        :string(10)       default("none"), not null
#  body_template    :text
#  description      :text             not null
#  enabled          :boolean          default(TRUE), not null
#  http_method      :string(10)       default("GET"), not null
#  kind             :string(10)       default("http"), not null
#  mcp_tools        :jsonb            not null
#  name             :string(80)       not null
#  parameters       :jsonb            not null
#  secret           :text
#  secret_hint      :string(4)
#  url              :string(2048)     not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#
# A tool of the AI agents (Agente de IA > Ferramentas): an API of another system
# that an agent may call while it answers a customer, to look something up or,
# when the agent allows it, to do something there (see Crm::AiTools::Toolbox).
#
# The administrator describes in plain words what it does and when to use it,
# the request (method, URL, authentication) and the parameters the AI fills.
# {{name}} in the path or query of the URL, or in a string of the JSON body
# template, is replaced by the value of that parameter.
#
# A tool of kind "mcp" is a remote MCP server (Streamable HTTP): the URL of the
# server, its authentication, and in mcp_tools the tools of the server the
# administrator allowed, as the server described them when they were chosen
# ([{ name, description, input_schema, read_only }], Crm::AiTools::McpClient).
# The agent sees those words, not what the server says later (CrmAiToolMcp).
#
# The secret (Bearer token or API key) is encrypted and never shown again: only
# its last characters. Changing where the requests go asks for the secret again,
# so nobody can send a saved token to another server.
class CrmAiTool < ApplicationRecord
  include CrmAiToolMcp
  include CrmAiToolSecret

  KINDS = %w[http mcp].freeze
  METHODS = %w[GET POST PUT PATCH DELETE].freeze
  BODY_METHODS = %w[POST PUT PATCH].freeze
  AUTH_TYPES = %w[none bearer header].freeze
  PARAMETER_TYPES = %w[string number integer boolean].freeze
  MAX_PER_ACCOUNT = 30
  MAX_NAME = 80
  MAX_DESCRIPTION = 1_000
  MAX_PARAMETERS = 10
  MAX_PARAMETER_DESCRIPTION = 300
  MAX_BODY_TEMPLATE = 4_000
  MAX_SECRET = 2_000
  HINT_LENGTH = 4
  # Validation context of "Listar ferramentas" (Crm::AiTools::Tester#discover).
  LISTING = :tool_listing
  PARAMETER_NAME = /\A[a-z][a-z0-9_]{0,39}\z/
  # Some services name their key header with an underscore (access_token).
  HEADER_NAME = /\A[A-Za-z0-9_-]{1,80}\z/
  # Headers that the request itself sets, or that would change how it travels.
  RESERVED_HEADERS = %w[host content-length content-type transfer-encoding connection cookie accept accept-encoding user-agent].freeze
  PLACEHOLDER = /\{\{\s*([a-z][a-z0-9_]{0,39})\s*\}\}/
  # The secret itself is never audited, only its last characters.
  AUDITED_ATTRIBUTES = %w[kind name description enabled http_method url auth_type auth_header_name secret_hint parameters
                          body_template mcp_tools].freeze

  belongs_to :account

  encrypts :secret

  audited associated_with: :account, only: AUDITED_ATTRIBUTES.map(&:to_sym), on: %i[create update destroy]

  validates :kind, inclusion: { in: KINDS, message: ->(*) { error_text(:kind_invalid) } }
  # Listing the tools of a server MCP (LISTING) needs only where it is and how to get in.
  with_options unless: :listing? do
    validates :name, presence: { message: ->(*) { error_text(:name_blank) } },
                     length: { maximum: MAX_NAME, message: ->(*) { error_text(:name_long) } }
    validates :description, presence: { message: ->(*) { error_text(:description_blank) } },
                            length: { maximum: MAX_DESCRIPTION, message: ->(*) { error_text(:description_long) } }
    validate :name_unique
  end
  validates :http_method, inclusion: { in: METHODS, message: ->(*) { error_text(:method_invalid) } }
  validates :auth_type, inclusion: { in: AUTH_TYPES, message: ->(*) { error_text(:auth_invalid) } }
  validates :body_template, length: { maximum: MAX_BODY_TEMPLATE, message: ->(*) { error_text(:body_long) } }
  validate :within_account_limit, on: :create
  validate :url_allowed
  validate :parameters_valid
  validate :body_template_valid
  validate :auth_valid
  validate :secret_needs_encryption

  before_validation :normalize
  before_validation :stamp_secret
  after_destroy_commit :leave_agents

  def self.error_text(key, **)
    I18n.t("crm_ai_tools.errors.#{key}", **)
  end

  # The name the AI calls it by: ASCII, unique in the account, at most 64 characters.
  def model_tool_name
    "api_#{id}_#{slug_of(name)}".first(64).delete_suffix('_')
  end

  def body?
    BODY_METHODS.include?(http_method)
  end

  # Names of the parameters used by {{name}} in the URL and in the body template.
  def placeholders_in(text)
    text.to_s.scan(PLACEHOLDER).flatten.uniq
  end

  def parameter_names
    parameters.pluck('name')
  end

  def listing?
    validation_context == LISTING
  end

  private

  def normalize
    self.name = name.to_s.squish.presence
    self.description = description.to_s.strip.presence
    self.kind = kind.to_s.strip.downcase.presence || 'http'
    normalize_request
    normalize_auth
  end

  def normalize_request
    self.url = url.to_s.strip.presence
    return normalize_mcp if mcp?

    self.http_method = http_method.to_s.strip.upcase.presence || 'GET'
    self.body_template = body? ? body_template.to_s.strip.presence : nil
    self.parameters = normalized_parameters
    self.mcp_tools = []
  end

  def normalize_auth
    self.auth_type = auth_type.to_s.strip.downcase.presence || 'none'
    self.auth_header_name = auth_type == 'header' ? auth_header_name.to_s.strip.presence : nil
    self.secret = secret.to_s.strip.presence if secret_changed?
    self.secret = nil if auth_type == 'none'
  end

  def normalized_parameters
    Array(parameters).filter_map do |item|
      item = item.to_h.stringify_keys
      next if item['name'].blank?

      { 'name' => item['name'].to_s.strip, 'type' => item['type'].to_s.strip.presence || 'string',
        'required' => ActiveModel::Type::Boolean.new.cast(item['required']) == true,
        'description' => item['description'].to_s.squish.presence }.compact
    end
  end

  def slug_of(text)
    I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_+|_+\z/, '')
  end

  def name_unique
    return if name.blank?

    others = CrmAiTool.where(account_id: account_id).where('LOWER(name) = ?', name.downcase)
    others = others.where.not(id: id) if persisted?
    errors.add(:name, self.class.error_text(:name_taken)) if others.exists?
  end

  def within_account_limit
    return if CrmAiTool.where(account_id: account_id).count < MAX_PER_ACCOUNT

    errors.add(:base, self.class.error_text(:too_many, max: MAX_PER_ACCOUNT))
  end

  def url_allowed
    return errors.add(:url, self.class.error_text(:url_blank)) if url.blank?

    placeholder = url_placeholder_error
    return errors.add(:url, self.class.error_text(placeholder)) if placeholder

    violation = Integrations::ExternalContactLookup::EndpointPolicy.violation(url.gsub(PLACEHOLDER, 'x'))
    errors.add(:url, self.class.error_text("url_#{violation}")) if violation
    unknown_placeholders(url, :url)
  end

  # The server never comes from the AI: no {{...}} before the path, and none at all for a server MCP.
  def url_placeholder_error
    return :url_placeholder_mcp if mcp? && url.include?('{{')

    :url_placeholder_in_host if url.match?(%r{\A[^/]*//[^/?#]*\{\{})
  end

  def parameters_valid
    return errors.add(:parameters, self.class.error_text(:parameters_too_many, max: MAX_PARAMETERS)) if parameters.size > MAX_PARAMETERS

    names = parameters.pluck('name')
    errors.add(:parameters, self.class.error_text(:parameter_name_taken)) if names.uniq.size != names.size
    parameters.each { |item| parameter_valid(item) }
  end

  def parameter_valid(item)
    errors.add(:parameters, self.class.error_text(:parameter_name_invalid, name: item['name'])) unless PARAMETER_NAME.match?(item['name'])
    errors.add(:parameters, self.class.error_text(:parameter_type_invalid, name: item['name'])) unless PARAMETER_TYPES.include?(item['type'])
    return if item['description'].to_s.length <= MAX_PARAMETER_DESCRIPTION

    errors.add(:parameters, self.class.error_text(:parameter_description_long, name: item['name']))
  end

  def body_template_valid
    return if body_template.blank?

    JSON.parse(body_template)
    unknown_placeholders(body_template, :body_template)
  rescue JSON::ParserError
    errors.add(:body_template, self.class.error_text(:body_invalid))
  end

  def unknown_placeholders(text, attribute)
    unknown = placeholders_in(text) - parameter_names
    errors.add(attribute, self.class.error_text(:placeholder_unknown, names: unknown.join(', '))) if unknown.any?
  end

  def auth_valid
    if auth_type == 'header' && (!HEADER_NAME.match?(auth_header_name.to_s) || RESERVED_HEADERS.include?(auth_header_name.to_s.downcase))
      errors.add(:auth_header_name, self.class.error_text(:header_invalid))
    end
    return if auth_type == 'none'

    secret_valid
  end

  # The published configuration of the agents stops naming it; drafts and
  # versions drop it when they are read (Crm::AiAgents::Config.without_gone).
  def leave_agents
    CrmAiAgent.where(account_id: account_id).where('tool_choices @> ?', [{ tool_id: id }].to_json).find_each do |agent|
      agent.update_columns(tool_choices: agent.tool_choices.reject { |choice| choice['tool_id'] == id }) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
