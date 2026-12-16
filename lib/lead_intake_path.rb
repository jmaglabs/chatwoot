# Remove the credential before the Rails request logger, Rack::Attack and
# exception reporting. Keep it only in a closure, never in route parameters.
class LeadIntakePath
  PREFIX = '/crm/leads/'.freeze
  MASK = "#{PREFIX}filtered".freeze
  KEY = 'crm.lead_credential'.freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    path = env['PATH_INFO']
    return @app.call(env) unless path.start_with?(PREFIX)

    token = path.delete_prefix(PREFIX).delete_suffix('/')
    env[KEY] = -> { token }
    env['PATH_INFO'] = MASK
    env['REQUEST_URI'] = MASK
    env['ORIGINAL_FULLPATH'] = MASK
    env['action_dispatch.parameter_filter'] = [/.*/]
    @app.call(env)
  end
end
