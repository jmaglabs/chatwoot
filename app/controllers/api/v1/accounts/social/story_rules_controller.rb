# The automatic stories: which days, at what times, where and from which files.
class Api::V1::Accounts::Social::StoryRulesController < Api::V1::Accounts::BaseController
  include SocialAccess

  HISTORY = 100

  before_action :fetch_rule, only: %i[update destroy history]

  def index
    found = rules.by_name.includes(SocialStoryRulePresenter::RULE).to_a
    presenter = SocialStoryRulePresenter.new(found)
    render json: { payload: found.map { |rule| presenter.rule(rule) } }
  end

  def create
    @rule = Current.account.social_story_rules.new(created_by: Current.user)
    @rule.update!(rule_params)
    render_rule(:created)
  end

  def update
    @rule.with_lock { @rule.update!(rule_params) }
    render_rule
  end

  def destroy
    @rule.destroy!
    head :no_content
  end

  # What each time gave, the newest first.
  def history
    slots = @rule.slots.includes(publication: SocialPresenter::PUBLICATION).order(runs_at: :desc).limit(HISTORY).to_a
    theirs = social_publications.where(id: slots.filter_map(&:publication_id)).ids.to_set
    payload = slots.map { |slot| SocialStoryRulePresenter.slot(slot, hidden: slot.publication && theirs.exclude?(slot.publication_id)) }
    render json: { payload: payload }
  end

  private

  # Only the ones whose networks the person works with.
  def rules
    others = SocialStoryRuleInbox.where.not(inbox_id: social_inboxes.select(:id)).select(:rule_id)
    Current.account.social_story_rules.where.not(id: others)
  end

  def fetch_rule
    @rule = rules.find(params[:id])
  end

  def rule_params
    sent = params.permit(:name, :active, :image_format, weekdays: [], times: [], mentions: []).to_h.symbolize_keys
    sent[:inboxes] = chosen_inboxes if params.key?(:inbox_ids)
    sent.merge(source_params)
  end

  def chosen_inboxes
    ids = Array(params[:inbox_ids]).map(&:to_i).uniq
    found = social_inboxes.where(id: ids).order(:id).to_a
    return found if found.size == ids.size

    @rule.errors.add(:base, I18n.t('social.publications.errors.inbox_gone'))
    raise ActiveRecord::RecordInvalid, @rule
  end

  # One or the other.
  def source_params
    return {} unless params.key?(:file_id) || params.key?(:collection_id)

    {
      file: Current.account.social_media_files.find_by(id: params[:file_id]),
      collection: Current.account.social_media_collections.find_by(id: params[:collection_id])
    }
  end

  def render_rule(status = :ok)
    render json: { payload: SocialStoryRulePresenter.new([@rule.reload]).rule(@rule) }, status: status
  end
end
