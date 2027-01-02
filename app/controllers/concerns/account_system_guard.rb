# Every endpoint of an account belongs to a system (AccountSystems), and a person only reaches
# the ones of the systems an administrator gave them. Whatever declares nothing belongs to the
# Chat, so a new endpoint starts closed to who only has another system.
#
#   account_system :social                         the whole controller
#   account_system :any, only: %i[index show]      these actions are open to every system
#
# The declaration of a controller comes before the ones it inherits. Bots and integrations are
# not people of the account and pass. A system the installation does not have (AccountSystems.available)
# is "not found" for everyone.
module AccountSystemGuard
  extend ActiveSupport::Concern

  ANY = 'any'.freeze

  included do
    class_attribute :account_system_rules, instance_writer: false, default: []
  end

  class_methods do
    def account_system(name, only: nil)
      name = name.to_s
      raise ArgumentError, "Unknown account system: #{name}" unless name == ANY || AccountSystems::NAMES.include?(name)

      self.account_system_rules = [{ system: name, only: only && Array(only).map(&:to_s) }] + account_system_rules
    end

    # The system of an action: the first declaration that covers it, or the Chat.
    def account_system_for(action)
      rule = account_system_rules.find { |item| item[:only].nil? || item[:only].include?(action.to_s) }
      rule ? rule[:system] : AccountSystems::DEFAULT
    end
  end

  private

  def ensure_account_system!
    system = self.class.account_system_for(action_name)
    return true if system == ANY
    return refuse_system(system, :unavailable, AccountSystems::UNAVAILABLE_CODE, :not_found) unless AccountSystems.available?(system)
    return true if @current_account_user.nil? || @current_account_user.system?(system)

    refuse_system(system, :refused, AccountSystems::REFUSED_CODE, :forbidden)
  end

  def refuse_system(system, reason, code, status)
    render json: { error: I18n.t("errors.account_systems.#{reason}", system: AccountSystems.label(system)), code: code }, status: status
  end
end
