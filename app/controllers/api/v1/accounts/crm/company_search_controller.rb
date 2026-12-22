# Leads > Buscar empresas (Crm::Leads::CompanySearch): companies of Google Maps
# through the Serper.dev key of the account, and leads from the chosen ones.
#   GET  /crm/company_search?q=&page=   - one page of companies (without q: only the key and the searches of the month)
#   POST /crm/company_search/leads      - { query, leads: [{ name, phone, website, address, category, rating, reviews }] }
# Who sees contacts searches; who also edits them creates the leads (ContactPolicy).
class Api::V1::Accounts::Crm::CompanySearchController < Api::V1::Accounts::Crm::BaseController
  LEAD_FIELDS = Crm::AiTeam::Agents::Prospector::LEAD_FIELDS

  requires_account_module :crm_leads

  rescue_from Crm::Leads::CompanySearch::Error, with: :render_search_error

  def show
    authorize Contact, :search?
    return render json: { usage: company_search.usage } if params[:q].blank?

    render json: company_search.search(params[:q], page: params[:page]).merge(usage: company_search.usage)
  end

  def leads
    authorize Contact, :create?
    result = company_search.create_leads(params[:query], lead_params)
    render json: result.slice('created', 'contact_ids', 'skipped', 'skipped_leads')
  end

  private

  def company_search
    @company_search ||= Crm::Leads::CompanySearch.new(Current.account, user: Current.user)
  end

  def lead_params
    Array(params.permit(leads: LEAD_FIELDS)[:leads]).map(&:to_h)
  end

  def render_search_error(error)
    render json: { code: error.code, message: error_message(error.code), usage: company_search.usage }, status: :unprocessable_content
  end

  def error_message(code)
    I18n.t("crm_company_search.errors.#{code}", default: I18n.t('crm_company_search.errors.failed'))
  end
end
