# The short links of the account (the Links system): the links, the report of clicks and the
# campaigns. For the people of the account who have that system; in an installation without an
# address for the links it does not exist (AccountSystemGuard).
class Api::V1::Accounts::ShortLinksController < Api::V1::Accounts::BaseController
  PER_PAGE = 25
  SORTS = { 'recent' => :recent_first, 'clicks' => :most_clicked_first }.freeze
  MAX_SUGGESTIONS = 50
  VALIDITY = %i[expires_at max_clicks].freeze

  account_system :links
  rescue_from ActiveRecord::RecordInvalid, with: :render_link_invalid
  rescue_from ActiveRecord::RecordNotUnique, with: :render_slug_taken
  before_action :authorize_links, only: %i[index create report campaigns]
  before_action :fetch_link, only: %i[show update destroy]

  def index
    found = filtered_links.public_send(SORTS.fetch(params[:sort].to_s, :recent_first))
                          .includes(:created_by).page(params[:page].to_s.to_i.clamp(1, 100_000)).per(PER_PAGE)
    render json: { payload: found.map { |link| link_json(link) }, meta: list_meta(found) }
  end

  def show
    render json: { payload: link_json(@link) }
  end

  def create
    link = links.create!(link_params.merge(created_by: Current.user))
    render json: { payload: link_json(link) }, status: :created
  end

  # The ending never changes: what was sent keeps opening the same link.
  def update
    @link.update!(link_params.except(:slug))
    render json: { payload: link_json(@link) }
  end

  def destroy
    @link.destroy!
    head :no_content
  end

  def report
    render json: { payload: ShortLinks::Report.new(Current.account, params).to_h }
  end

  # The campaigns in use, with the total of each one, and the sources and mediums already typed.
  def campaigns
    rows = links.where.not(utm_campaign: nil).group(:utm_campaign)
                .pluck(:utm_campaign, Arel.sql('COUNT(*)'), Arel.sql('SUM(clicks_count)'), Arel.sql('MAX(last_clicked_at)'))
    payload = rows.map { |name, count, clicks, last| { name: name, links_count: count, clicks_count: clicks.to_i, last_clicked_at: last&.to_i } }
    render json: {
      payload: payload.sort_by { |row| [-row[:clicks_count], row[:name]] },
      meta: { sources: typed(:utm_source), mediums: typed(:utm_medium) }
    }
  end

  private

  def links
    ShortLink.where(account_id: Current.account.id)
  end

  def filtered_links
    found = links.in_state(params[:state])
    found = found.where(utm_campaign: params[:campaign].to_s.delete("\0")) if params[:campaign].present?
    params[:q].present? ? found.matching(params[:q]) : found
  end

  def authorize_links
    authorize ShortLink
  end

  def fetch_link
    @link = links.find(params[:id])
    authorize @link
  end

  # A validity that came as a list or as an object goes to the link as the text it is, and the link
  # refuses it. Left out, like the rest of what is not of the form, it would make a link with no end.
  def link_params
    taken = params.permit(:destination_url, :title, :slug, :expires_at, :max_clicks, :active, *ShortLink::TAGS)
    VALIDITY.each { |name| taken[name] = params[name].to_s if params.key?(name) && !taken.key?(name) }
    taken
  end

  def typed(tag)
    links.where.not(tag => nil).distinct.order(tag).limit(MAX_SUGGESTIONS).pluck(tag)
  end

  def list_meta(found)
    {
      count: found.total_count, current_page: found.current_page, per_page: PER_PAGE,
      total: links.count, max_links: ShortLink::MAX_PER_ACCOUNT, base_url: ShortLinks.base_url
    }
  end

  def link_json(link)
    link.slice(:id, :slug, :short_url, :destination_url, :target_url, :title, :active, :state, :clicks_count, :max_clicks, *ShortLink::TAGS)
        .merge(expires_at: link.expires_at&.to_i, last_clicked_at: link.last_clicked_at&.to_i,
               created_at: link.created_at.to_i, updated_at: link.updated_at.to_i,
               created_by: link.created_by&.slice(:id, :name))
  end

  def render_link_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end

  # Two people asked for the same ending at the same moment.
  def render_slug_taken
    render json: { message: ShortLink.error_text(:slug_taken), attributes: [:slug] }, status: :unprocessable_content
  end
end
