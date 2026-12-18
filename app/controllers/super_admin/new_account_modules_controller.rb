# Super Admin > Settings > New account resources: which AccountModules a new account starts with.
# Existing accounts never change here; each one has its own "Resources" tab.
class SuperAdmin::NewAccountModulesController < SuperAdmin::ApplicationController
  def show
    @enabled = AccountModules.new_account_names
  end

  def update
    wanted = Array(params[:modules]).map(&:to_s) & AccountModules::NAMES
    unchanged = wanted.sort == AccountModules.new_account_names.sort
    AccountModules.save_new_account_names!(wanted) unless unchanged

    redirect_to super_admin_new_account_modules_path, notice: t(unchanged ? '.unchanged' : '.saved')
  end
end
