class CsatSurveyResponsePolicy < ApplicationPolicy
  def index?
    @account_user.allowed?('report_manage')
  end

  def metrics?
    @account_user.allowed?('report_manage')
  end

  def download?
    @account_user.allowed?('report_manage')
  end
end
