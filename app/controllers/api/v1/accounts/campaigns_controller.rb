# Inbox campaigns. A role with campaign_manage sees and sends only the
# campaigns of the inboxes the person is in (administrators: all of them).
class Api::V1::Accounts::CampaignsController < Api::V1::Accounts::BaseController
  # Authorize first: someone without campaign_manage gets a 401, not a 404.
  before_action :check_authorization
  before_action :campaign, except: [:index, :create]
  requires_account_module :campaigns

  def index
    @campaigns = account_campaigns
  end

  def show; end

  def create
    ensure_inbox_in_reach!(campaign_params[:inbox_id])
    @campaign = Current.account.campaigns.create!(campaign_params)
  end

  def update
    ensure_inbox_in_reach!(campaign_params[:inbox_id]) if campaign_params.key?(:inbox_id)
    @campaign.with_lock do
      if @campaign.one_off? && !@campaign.active?
        render json: { error: 'The campaign has already started' }, status: :unprocessable_entity
      else
        @campaign.update!(campaign_params)
      end
    end
  end

  def destroy
    @campaign.destroy!
    head :ok
  end

  private

  def campaign
    @campaign ||= account_campaigns.find_by!(display_id: params[:id])
  end

  def account_campaigns
    return Current.account.campaigns if Current.account_user.administrator?

    Current.account.campaigns.where(inbox_id: Current.user.assigned_inboxes.select(:id))
  end

  def ensure_inbox_in_reach!(inbox_id)
    return if Current.account_user.administrator?
    raise Pundit::NotAuthorizedError unless Current.user.assigned_inboxes.exists?(id: inbox_id)
  end

  def campaign_params
    params.require(:campaign).permit(:title, :description, :message, :enabled, :trigger_only_during_business_hours, :inbox_id, :sender_id,
                                     :scheduled_at, audience: [:type, :id], trigger_rules: {}, template_params: {})
  end
end
