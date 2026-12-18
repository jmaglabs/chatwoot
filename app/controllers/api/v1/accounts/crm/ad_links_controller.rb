# Tracked links of the Google ads (Configurações > Google Ads). They work without
# the Google login: the login is only for the spend. Administrators only.
class Api::V1::Accounts::Crm::AdLinksController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_ads
  rescue_from ActiveRecord::RecordInvalid, with: :render_link_invalid
  before_action :authorize_links, only: %i[index create]
  before_action :fetch_link, only: %i[update destroy]

  def index
    render json: {
      payload: links.recent_first.includes(inbox: :channel).map { |link| link_json(link) },
      meta: { inboxes: inboxes, url_suffix: CrmAdLink::URL_SUFFIX, max_links: CrmAdLink::MAX_PER_ACCOUNT }
    }
  end

  def create
    render json: { payload: link_json(links.create!(link_params)) }, status: :created
  end

  def update
    @link.update!(link_params)
    render json: { payload: link_json(@link) }
  end

  def destroy
    @link.destroy!
    head :no_content
  end

  private

  def links
    CrmAdLink.where(account_id: Current.account.id)
  end

  def authorize_links
    authorize CrmAdLink
  end

  def fetch_link
    @link = links.find(params[:id])
    authorize @link
  end

  def link_params
    params.permit(:name, :title, :description, :message, :inbox_id)
  end

  def inboxes
    Current.account.inboxes.includes(:channel).order_by_name.filter_map do |inbox|
      phone = CrmAdLink.phone_of(inbox)
      { id: inbox.id, name: inbox.name, phone: phone } if phone
    end
  end

  def link_json(link)
    link.slice(:id, :name, :title, :description, :message, :inbox_id, :url, :clicks_count, :conversations_count)
        .merge(inbox_name: link.inbox.name, created_at: link.created_at.to_i)
  end

  def render_link_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
