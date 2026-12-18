# Refuses a controller's actions with 403 while its fork module is off for
# the current account (Super Admin > account > Modules). See AccountModules.
#
#   requires_account_module :crm_funnels
module AccountModuleGuard
  extend ActiveSupport::Concern

  class_methods do
    def requires_account_module(name, **)
      name = name.to_s
      raise ArgumentError, "Unknown account module: #{name}" unless AccountModules::NAMES.include?(name)

      before_action(-> { ensure_account_module!(name) }, **)
    end
  end

  private

  # Renders the 403 and returns false when the module is off (a before_action
  # that renders halts the chain).
  def ensure_account_module!(name)
    return true if AccountModules.enabled?(Current.account, name)

    render json: { error: I18n.t('errors.account_modules.disabled', module: AccountModules.label(name)),
                   code: AccountModules::DISABLED_CODE }, status: :forbidden
  end
end
