# The companies of the list, from its search and situation.
class CompanyListFinder
  def initialize(account, params)
    @account = account
    @params = params
  end

  def perform
    companies = @account.companies
    companies = companies.search_by_name_or_domain(@params[:q].to_s) if @params[:q].present?
    companies = companies.in_situation(@params[:situation]) if @params[:situation].present?
    companies
  end
end
