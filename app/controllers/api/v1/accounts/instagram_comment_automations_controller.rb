# The automations of the comments of Instagram and what each one did (runs). Only administrators. An automation is always
# created turned off; `enabled` in the update turns it on or off.
class Api::V1::Accounts::InstagramCommentAutomationsController < Api::V1::Accounts::BaseController
  include InstagramCommentsAccess

  RUNS_PER_PAGE = 25

  before_action :check_admin_authorization?
  before_action :set_automation, except: [:index, :create]

  def index
    render json: { payload: InstagramCommentAutomationPresenter.list(automations.order(:name, :id)),
                   meta: { paused: CrmSendSetting.paused?(Current.account), ai_ready: ai_ready? } }
  end

  def show
    render_automation
  end

  def create
    @automation = social_inboxes.find(params[:inbox_id]).instagram_comment_automations.create!(account: Current.account, **automation_params)
    render_automation
  end

  def update
    @automation.assign_attributes(automation_params)
    @automation.enabled_at = enabled_at if params.key?(:enabled)
    @automation.save!
    render_automation
  end

  def destroy
    @automation.destroy!
    head :no_content
  end

  def runs
    runs = @automation.runs.includes(:conversation, instagram_comment: [:instagram_post, { inbox: :channel }]).order(created_at: :desc, id: :desc)
                      .page(params[:page]).per(RUNS_PER_PAGE).without_count
    render json: { payload: runs.map { |run| InstagramCommentAutomationPresenter.run(run) }, meta: { next_page: runs.next_page } }
  end

  private

  def automations
    InstagramCommentAutomation.where(inbox_id: social_inboxes.select(:id)).includes(inbox: :channel)
  end

  def set_automation
    @automation = automations.find(params[:id])
  end

  def automation_params
    params.permit(:name, :all_posts, :match_type, :once_per_post, :direct_text, :ai_mode, :ai_instructions, :ai_daily_limit,
                  post_ids: [], keywords: [], public_replies: [], direct_buttons: [:title, :url], ai_human_topics: []).to_h.symbolize_keys
  end

  # Turning on what is already on keeps since when it counts.
  def enabled_at
    (@automation.enabled_at || Time.current) if ActiveModel::Type::Boolean.new.cast(params[:enabled])
  end

  def render_automation
    render json: { payload: InstagramCommentAutomationPresenter.detail(@automation), meta: { ai_ready: ai_ready? } }
  end

  def ai_ready?
    Instagram::Comments::AiReply.ready?(Current.account)
  end
end
