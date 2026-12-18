# Spend and return of the ads (Crm::Ads::Report), on the screen or as CSV. The
# money of the account: CrmAdPolicy#report? lets only administrators in.
class Api::V1::Accounts::Crm::AdReportsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_ads
  CSV_COLUMNS = %i[campaign adset ad ad_id currency spend impressions clicks conversations leads sales sales_without_value
                   revenue cost_per_conversation cost_per_lead cost_per_sale return].freeze

  before_action -> { authorize CrmAd, :report? }

  def show
    respond_to do |format|
      format.json { render json: report.perform }
      format.csv { send_data "\uFEFF#{csv}", type: 'text/csv; charset=utf-8', filename: 'anuncios.csv' }
    end
  end

  private

  def report
    @report ||= Crm::Ads::Report.new(
      account: Current.account, platform: params[:platform], ad_account_id: params[:ad_account_id], currency: params[:currency],
      period: Crm::Ads::ReportPeriod.new(Current.account, days: params[:days], from: params[:from], to: params[:to])
    )
  end

  def csv
    CSVSafe.generate do |file|
      file << CSV_COLUMNS.map { |column| I18n.t("crm_ad_report.csv.#{column}") }
      report.ad_rows.each { |row| file << row.values_at(*CSV_COLUMNS) }
    end
  end
end
