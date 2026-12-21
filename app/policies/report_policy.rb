class ReportPolicy < ApplicationPolicy
  def view?
    @account_user.allowed?('report_manage')
  end
end
