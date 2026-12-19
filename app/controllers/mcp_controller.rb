# Servidor MCP: POST /mcp (Streamable HTTP, só JSON, sem sessão).
#
# A chave vem em "Authorization: Bearer <chave>" ou no cabeçalho api_access_token
# e decide o que se abre, nunca os dois:
# - token de acesso do robô (Configurações > Robôs > Editar): atender conversas
#   (Mcp::BotProfile). Gerar um token novo revoga o anterior. Só robôs de conta;
#   o robô interno de um agente de IA não entra.
# - acesso de configuração (Agentes de IA > Configurar com uma IA externa):
#   melhorar os agentes de IA (CrmAiMcpAccess, Mcp::AiAgents::Profile).
# GET e DELETE: 405 (não há fluxo SSE nem sessão).
#
# O corpo é lido aqui, depois da autenticação, e nunca vai para o log: pode ter
# mensagens e dados de clientes.
class McpController < ActionController::API
  MAX_BODY_BYTES = 256.kilobytes

  before_action :verify_origin
  before_action :authenticate!, only: :create

  def create
    body = read_body
    return render_error(413, -32_600, 'Request too large') unless body

    reply = Mcp::Server.new(profile: @profile, headers: request.headers, remote_ip: request.remote_ip).handle(JSON.parse(body))
    reply.body ? render(json: reply.body, status: reply.status) : head(reply.status)
  rescue JSON::ParserError
    render_error(400, -32_700, 'Parse error')
  end

  def method_not_allowed
    response.set_header('Allow', 'POST')
    head :method_not_allowed
  end

  private

  def process_action(*)
    request.set_header('action_dispatch.parameter_filter', [/.*/])
    request.set_header('action_dispatch.request.request_parameters', {})
    super
  end

  # nil quando passa do limite
  def read_body
    return if request.content_length.to_i > MAX_BODY_BYTES

    request.body.rewind
    body = request.body.read(MAX_BODY_BYTES + 1).to_s
    body if body.bytesize <= MAX_BODY_BYTES
  end

  # Navegadores mandam Origin; clientes de linha de comando, não.
  def verify_origin
    origin = request.headers['Origin']
    return if origin.blank? || origin == allowed_origin

    render_error(403, -32_600, 'Forbidden origin')
  end

  def allowed_origin
    uri = URI.parse(ENV.fetch('FRONTEND_URL', ''))
    port = uri.port && uri.port != uri.default_port ? ":#{uri.port}" : ''
    "#{uri.scheme}://#{uri.host}#{port}"
  rescue URI::InvalidURIError
    nil
  end

  def authenticate!
    token = bearer_token || request.headers['api_access_token'].presence
    @profile = CrmAiMcpAccess.token?(token) ? ai_agents_profile(token) : bot_profile(token)
    return if @profile

    response.set_header('WWW-Authenticate', 'Bearer realm="chatwoot-mcp"')
    render_error(401, -32_001, 'Invalid or missing access token. An access also stops when it is revoked or when who created it is ' \
                               'no longer an administrator.')
  end

  def ai_agents_profile(token)
    access = CrmAiMcpAccess.authenticate(token)
    return if access.nil?

    access.mark_used!
    Mcp::AiAgents::Profile.new(access)
  end

  def bot_profile(token)
    owner = AccessToken.find_by(token: token)&.owner if token.present?
    Mcp::BotProfile.new(owner) if owner.is_a?(AgentBot) && owner.account_id.present? && !owner.crm_ai_agent?
  end

  def bearer_token
    scheme, token = request.authorization.to_s.split(' ', 2)
    token.to_s.strip.presence if scheme&.casecmp?('Bearer')
  end

  def render_error(status, code, message)
    render json: { jsonrpc: '2.0', id: nil, error: { code: code, message: message } }, status: status
  end
end
