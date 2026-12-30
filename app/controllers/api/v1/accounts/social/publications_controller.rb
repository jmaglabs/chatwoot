# The posts and the stories made here: drafts, scheduled, on their way and failed. The posts that are already out are in
# PostsController; the stories and what went to Google Business stay here (published).
class Api::V1::Accounts::Social::PublicationsController < Api::V1::Accounts::BaseController
  include SocialAccess

  PER_PAGE = 24
  PER_MONTH = 500
  GROUPS = { 'scheduled' => %w[scheduled publishing], 'draft' => %w[draft], 'failed' => %w[failed],
             'published' => %w[published] }.freeze
  # What went out is in the calendar as a post.
  IN_CALENDAR = %w[scheduled publishing failed].freeze

  # What is going out now has no time.
  NEXT_FIRST = SocialPublication.arel_table[:scheduled_at].asc.nulls_first.freeze

  before_action :fetch_publication, except: %i[index create]

  rescue_from Social::SavePublication::Refused, with: :render_refusal

  # status: one of GROUPS. month: '2026-12', what has a time in it (the calendar). inbox_id or google_profile_id: only one
  # network. google: only what goes to Google Business, and the drafts made in its page.
  # kind: 'story' for the stories; posts without it.
  def index
    page = found_publications.includes(SocialPresenter::PUBLICATION).page(params[:page]).per(month ? PER_MONTH : PER_PAGE)
    render json: { payload: page.map { |publication| SocialPresenter.publication(publication) },
                   meta: { next_page: page.next_page, counts: counts, **page_meta } }
  end

  def show
    render_publication
  end

  # request_id is made by the page: the same post sent twice (a double click, a lost answer) is kept once, with what came last.
  def create
    @publication = social_publications.find_by(request_id: params[:request_id]) if params[:request_id].present?
    return render_publication if @publication && !@publication.editable?

    @publication ||= new_publication
    save_publication
    render_publication(:created)
  rescue ActiveRecord::RecordNotUnique
    @publication = social_publications.find_by!(request_id: params[:request_id])
    render_publication
  end

  def update
    save_publication
    render_publication
  end

  def destroy
    @publication.with_lock { @publication.deletable? ? @publication.destroy! : refuse(:already_sent) }
    head :no_content
  end

  def publish
    Social::Publishing::Start.new(@publication).now
    render_publication
  end

  # Back to the drafts.
  def cancel
    @publication.with_lock { @publication.scheduled? ? @publication.update!(status: SocialPublication::DRAFT) : refuse(:already_sent) }
    render_publication
  end

  # target_id: a network the person looked at, where the post is not.
  def retry
    Social::Publishing::Start.new(@publication).again(target_id: params[:target_id].presence)
    render_publication
  end

  # The person looked at the network, and the post is there.
  def confirm
    @publication.with_lock do
      target = @publication.targets.unconfirmed.find(params[:target_id])
      target.finish!(SocialPublicationTarget::PUBLISHED, published_at: target.step_at, error_kind: nil, error_detail: nil)
      @publication.published! if @publication.targets.reload.all?(&:published?)
    end
    render_publication
  end

  private

  def chosen_publications
    chosen = social_publications.where(kind: params[:kind] == SocialPublication::STORY ? SocialPublication::STORY : SocialPublication::POST)
    return chosen.with_target(SocialPublicationTarget.where(inbox_id: params[:inbox_id])) if params[:inbox_id].present?
    return chosen.with_target(of_google_profile) if params[:google_profile_id].present?

    params[:google].present? ? chosen.with_target(SocialPublicationTarget.to_google).or(without_network(chosen)) : chosen
  end

  def of_google_profile
    SocialPublicationTarget.where(google_business_profile_id: params[:google_profile_id])
  end

  def without_network(chosen)
    chosen.where.not(id: SocialPublicationTarget.select(:publication_id)).where("social_publications.google_post <> '{}'")
  end

  def found_publications
    return in_calendar.order(:scheduled_at, :id) if month
    return chosen_publications.where(status: GROUPS['scheduled']).order(NEXT_FIRST, :id) if params[:status] == 'scheduled'

    chosen_publications.where(status: GROUPS.fetch(params[:status], GROUPS['draft'])).order(updated_at: :desc, id: :desc)
  end

  # What went out only to Google is nowhere else; the rest is there as a post of its network.
  def in_calendar
    elsewhere = SocialPublicationTarget.where.not(inbox_id: nil).select(:publication_id)
    sent = SocialPublicationTarget.to_google.where(published_at: month)
    sent = params[:google_profile_id].present? ? sent.merge(of_google_profile) : sent.where.not(publication_id: elsewhere)
    chosen = chosen_publications
    chosen.where(status: IN_CALENDAR, scheduled_at: month).or(chosen.published.with_target(sent))
  end

  def fetch_publication
    @publication = social_publications.find(params[:id])
  end

  def new_publication
    story = { kind: SocialPublication::STORY, image_format: SocialPublication::STORY_FORMATS.first } if params[:kind] == SocialPublication::STORY
    Current.account.social_publications.new(request_id: params[:request_id], created_by: Current.user, **story.to_h)
  end

  def save_publication
    permitted = params.permit(:caption, :link, :image_format, :send, :scheduled_at, inbox_ids: [], google_profile_ids: [], file_ids: [], mentions: [],
                                                                                    google_post: Social::GooglePost::FIELDS)
    Social::SavePublication.new(@publication, social_inboxes, google_profiles: social_google_profiles).perform(permitted)
  end

  def counts
    by_status = chosen_publications.group(:status).count
    GROUPS.transform_values { |statuses| by_status.values_at(*statuses).compact.sum }
  end

  def month
    SocialPresenter.month(Current.account, params[:month])
  end

  def render_publication(status = :ok)
    render json: { payload: SocialPresenter.publication(@publication.reload) }, status: status
  end

  def refuse(reason)
    raise Social::SavePublication::Refused, I18n.t("social.publications.errors.#{reason}")
  end

  def render_refusal(error)
    render json: { error: error.message }, status: :unprocessable_entity
  end
end
