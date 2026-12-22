# Funnel campaigns ("Campanhas do funil"), for administrators and the roles with
# campaign_manage. A role reaches only the campaigns and audiences of the funnels it
# sees (CrmFunnelPolicy::Scope), and sends only through the inboxes the person is in.
# A campaign is a draft until someone starts it
# (POST start); only drafts change.
# Campaigns of other accounts are a 404.
class Api::V1::Accounts::Crm::CampaignsController < Api::V1::Accounts::Crm::BaseController
  LIST_LIMIT = 100
  RECIPIENTS_LIMIT = 50

  rescue_from ActiveRecord::RecordInvalid, with: :render_campaign_invalid

  requires_account_module :crm_campaigns

  before_action :fetch_campaign, only: [:show, :update, :destroy, :start, :cancel]

  def index
    authorize CrmCampaign
    @campaigns = account_campaigns.includes(:followup_flow, :created_by, :started_by).recent_first.limit(LIST_LIMIT).to_a
    @progress = Crm::Campaigns::Progress.new(@campaigns)
    funnel_ids = @campaigns.filter_map { |campaign| campaign.audience['funnel_id'] }.uniq
    @funnel_names = CrmFunnel.where(account_id: Current.account.id, id: funnel_ids).pluck(:id, :name).to_h
  end

  def show
    authorize @campaign
    render_details
  end

  def create
    authorize CrmCampaign
    @campaign = account_campaigns.new(campaign_params.merge(created_by: current_user))
    @campaign.save!
    render_details(status: :created)
  end

  def update
    authorize @campaign
    updated = @campaign.with_lock { @campaign.editable? && @campaign.update!(campaign_params) }
    return render_campaign_error('not_editable') unless updated

    render_details
  end

  def destroy
    authorize @campaign
    deleted = @campaign.with_lock { @campaign.deletable? && @campaign.destroy! }
    return render_campaign_error('not_deletable') unless deleted

    head :ok
  end

  # Who the audience reaches right now. Saves nothing.
  def preview
    authorize CrmCampaign
    @audience = Crm::Campaigns::Audience.new(Current.account, audience_in_reach(params[:audience]))
    key = @audience.error
    render_campaign_error(key) if key
  end

  def start
    authorize @campaign
    ensure_sendable!
    Crm::Campaigns::Launcher.new(@campaign, user: current_user).start!
    render_details
  rescue Crm::Campaigns::Launcher::Refused => e
    render json: { message: e.message, code: e.key }, status: :unprocessable_entity
  end

  def cancel
    authorize @campaign
    return render_campaign_error('not_cancellable') unless Crm::Campaigns::Canceller.new(@campaign).cancel!

    @campaign.reload
    render_details
  end

  private

  def account_campaigns
    campaigns = CrmCampaign.where(account_id: Current.account.id)
    return campaigns if Current.account_user.administrator?

    campaigns.where("(crm_campaigns.audience->>'funnel_id')::bigint IN (?)", funnel_ids_in_reach)
  end

  def funnel_ids_in_reach
    @funnel_ids_in_reach ||= policy_scope(CrmFunnel).where(account_id: Current.account.id).pluck(:id)
  end

  # Administrators: the audience as sent. A role: a funnel it sees and only the inboxes the
  # person is in (all of them when none is chosen).
  def audience_in_reach(raw)
    return raw if Current.account_user.administrator?

    audience = Crm::Campaigns::Audience.normalize(raw)
    raise Pundit::NotAuthorizedError unless funnel_ids_in_reach.include?(audience['funnel_id'])

    mine = Current.user.assigned_inboxes.pluck(:id)
    chosen = audience['inbox_ids'].presence || mine
    raise Pundit::NotAuthorizedError if chosen.empty? || (chosen - mine).any?

    audience.merge('inbox_ids' => chosen)
  end

  # A role starts only a campaign limited to inboxes the person is in (a draft of an
  # administrator without inboxes reaches all of them).
  def ensure_sendable!
    return if Current.account_user.administrator?

    ids = Array(@campaign.audience['inbox_ids'])
    raise Pundit::NotAuthorizedError if ids.empty? || (ids - Current.user.assigned_inboxes.pluck(:id)).any?
  end

  # Someone without campaign_manage gets a 401 before the lookup, not a 404.
  def fetch_campaign
    authorize CrmCampaign, "#{action_name}?"
    @campaign = account_campaigns.find(params[:id])
  end

  def campaign_params
    @campaign_params ||= begin
      permitted = params.permit(:name, :kind, :content, :followup_flow_id).to_h
      raw = params.to_unsafe_h
      permitted[:audience] = audience_in_reach(raw[:audience].is_a?(Hash) ? raw[:audience] : {}) if raw.key?(:audience)
      permitted
    end
  end

  def render_details(status: :ok)
    @progress = Crm::Campaigns::Progress.new([@campaign])
    @recipients = @campaign.recipients.includes(:crm_task, :followup_run, conversation: [:contact, :inbox])
                           .order(updated_at: :desc, id: :desc).limit(RECIPIENTS_LIMIT)
    render :show, status: status
  end

  # Plain sentences (no attribute prefix) plus the fields to highlight.
  def render_campaign_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names,
                   field_errors: errors.to_hash.transform_values(&:uniq) }, status: :unprocessable_entity
  end

  def render_campaign_error(key)
    render json: { message: I18n.t("crm_campaigns.errors.#{key}"), code: key }, status: :unprocessable_entity
  end
end
