# Starts a draft campaign: the administrator's explicit "Start". Nothing else
# starts a campaign (no schedule, no automatic start).
#
# Resolves the audience, refuses what cannot go out (flow off, account paused,
# no cards, more than Crm::Campaigns::Audience::MAX_RECIPIENTS), writes one
# pending recipient per card and hands them to Crm::Campaigns::ProcessJob.
#
#   Crm::Campaigns::Launcher.new(campaign, user: current_user).start!
#   # => the campaign, now running; raises Crm::Campaigns::Launcher::Refused
class Crm::Campaigns::Launcher
  class Refused < StandardError
    attr_reader :key, :details

    def initialize(key, details = {})
      @key = key
      @details = details
      super(I18n.t("crm_campaigns.errors.#{key}", **details))
    end
  end

  def initialize(campaign, user:)
    @campaign = campaign
    @user = user
  end

  def start!
    check!
    rows = @campaign.audience_filter.recipients
    refuse!('audience_empty') if rows.empty?
    refuse!('audience_too_large', max: Crm::Campaigns::Audience::MAX_RECIPIENTS) if rows.size > Crm::Campaigns::Audience::MAX_RECIPIENTS

    CrmCampaign.transaction do
      @campaign.lock!
      refuse!('not_draft') unless @campaign.draft?
      save_recipients(rows)
      @campaign.update!(status: :running, started_at: Time.current, started_by: @user.is_a?(User) ? @user : nil,
                        recipients_count: rows.size)
    end
    Crm::Campaigns::ProcessJob.perform_later(@campaign.id)
    @campaign
  end

  private

  def check!
    refuse!('not_draft') unless @campaign.draft?
    refuse!('flow_inactive') if @campaign.kind_flow? && !flow_ready?
    refuse!('account_paused') if CrmSendSetting.paused?(@campaign.account_id)

    key = @campaign.audience_filter.error
    refuse!(key) if key
  end

  def flow_ready?
    flow = @campaign.followup_flow
    flow.present? && flow.account_id == @campaign.account_id && flow.active? && flow.steps.present?
  end

  def save_recipients(rows)
    now = Time.current
    CrmCampaignRecipient.insert_all!( # rubocop:disable Rails/SkipsModelValidations
      rows.map do |row|
        row.merge(account_id: @campaign.account_id, campaign_id: @campaign.id, status: 'pending', created_at: now, updated_at: now)
      end
    )
  end

  def refuse!(key, details = {})
    raise Refused.new(key, details)
  end
end
