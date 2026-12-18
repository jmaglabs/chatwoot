# Super Admin > Settings > New account resources: which AccountModules a new account starts with.
# Existing accounts never change here; each one has its own "Resources" tab.
class SuperAdmin::NewAccountModulesController < SuperAdmin::ApplicationController
  def show
    @enabled = AccountModules.new_account_names
    @last_change = AccountModules.last_new_account_change
  end

  def update
    wanted = Array(params[:modules]).map(&:to_s) & AccountModules::NAMES
    before = AccountModules.new_account_names
    return redirect_to(super_admin_new_account_modules_path, notice: t('.unchanged')) if wanted.sort == before.sort

    config = AccountModules.save_new_account_names!(wanted)
    AuditLogs::Recorder.new_account_modules(config, current_super_admin, request.remote_ip, before: before, after: wanted)
    redirect_to super_admin_new_account_modules_path, notice: t('.saved')
  end
end
