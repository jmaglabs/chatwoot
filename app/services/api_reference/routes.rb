# The HTTP routes of this installation, in the same format as the paths of the OpenAPI file:
# "GET /api/v1/accounts/{}/crm/funnels/{}" (the names of the path params do not matter).
module ApiReference::Routes
  module_function

  # What this installation answers: the routes of a system it does not have (AccountSystems) are left out.
  def signatures
    missing = AccountSystems::NAMES - AccountSystems.available
    return all.keys.to_set if missing.empty?

    all.reject { |_, found| missing.include?(system_of(found)) }.keys.to_set
  end

  # The system of a route of an account (AccountSystemGuard), or nil.
  def system_of(found)
    controller = "#{found[:controller]}_controller".camelize.safe_constantize
    controller.account_system_for(found[:action]) if controller.respond_to?(:account_system_for)
  end

  # signature => { route: "GET /api/v1/accounts/:account_id/...", controller: "api/v1/...", action: "index" }
  def all
    Rails.application.routes.routes.each_with_object({}) do |route, found|
      controller = route.defaults[:controller]
      next if controller.blank? # another program inside this one, such as the Sidekiq panel

      path = route.path.spec.to_s.delete_suffix('(.:format)')
      route.verb.split('|').each do |verb|
        found[signature(verb, path)] ||= { route: "#{verb} #{path}", controller: controller, action: route.defaults[:action] }
      end
    end
  end

  def signature(verb, path)
    "#{verb.to_s.upcase} #{path.gsub(/\{\w+\}|[:*]\w+/, '{}')}"
  end
end
