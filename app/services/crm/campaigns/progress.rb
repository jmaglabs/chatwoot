# What happened to the recipients of funnel campaigns, for the screens.
#
# A message recipient is stored as `queued` once its bubbles are in the
# outbound queue; the queue itself knows the rest. Per conversation:
#   any bubble failed            -> failed (its error_code)
#   any bubble skipped           -> skipped (its error_code, e.g. outside the
#                                   messaging window, contact opted out later)
#   any bubble still waiting     -> queued
#   every bubble sent            -> sent
#   otherwise (cancelled bubbles) -> cancelled
# Flow recipients keep their stored status (enrolled, skipped, ...).
#
#   progress = Crm::Campaigns::Progress.new([campaign])
#   progress.counts(campaign)        # => { 'pending' => 0, 'queued' => 3, 'sent' => 10, ... }
#   progress.state(recipient)        # => ['sent', nil] / ['skipped', 'messaging_window_closed']
class Crm::Campaigns::Progress
  STATUS_SQL = <<~SQL.squish.freeze
    CASE
      WHEN bool_or(crm_outbound_messages.status = #{CrmOutboundMessage.statuses[:failed]}) THEN 'failed'
      WHEN bool_or(crm_outbound_messages.status = #{CrmOutboundMessage.statuses[:skipped]}) THEN 'skipped'
      WHEN bool_or(crm_outbound_messages.status = #{CrmOutboundMessage.statuses[:queued]}) THEN 'queued'
      WHEN bool_and(crm_outbound_messages.status = #{CrmOutboundMessage.statuses[:sent]}) THEN 'sent'
      ELSE 'cancelled'
    END
  SQL
  ERROR_SQL = <<~SQL.squish.freeze
    MAX(crm_outbound_messages.error_code) FILTER (WHERE crm_outbound_messages.status IN
      (#{CrmOutboundMessage.statuses[:failed]}, #{CrmOutboundMessage.statuses[:skipped]}))
  SQL
  QUEUED_RECIPIENTS_JOIN = <<~SQL.squish.freeze
    INNER JOIN crm_campaign_recipients ON crm_campaign_recipients.campaign_id = crm_outbound_messages.source_id
      AND crm_campaign_recipients.conversation_id = crm_outbound_messages.conversation_id
      AND crm_campaign_recipients.status = 'queued'
  SQL

  def initialize(campaigns)
    @campaigns = Array(campaigns)
  end

  # Recipients per shown status, every status present (0 when none).
  def counts(campaign)
    totals = CrmCampaignRecipient::STATUSES.index_with(0).merge(stored_counts[campaign.id] || {})
    return totals unless campaign.kind_message?

    # Queued recipients whose bubbles already ended move to that end state.
    (delivery[campaign.id] || {}).each_value do |(status, _error_code)|
      next if status == 'queued'

      totals[status] += 1
      totals['queued'] -= 1
    end
    totals
  end

  # [status, error_code] to show for one recipient.
  def state(recipient)
    return [recipient.status, recipient.error_code] unless recipient.queued?

    delivery.dig(recipient.campaign_id, recipient.conversation_id) || ['queued', nil]
  end

  private

  def stored_counts
    @stored_counts ||= CrmCampaignRecipient.where(campaign_id: @campaigns.map(&:id))
                                           .group(:campaign_id, :status).count
                                           .each_with_object({}) do |((campaign_id, status), count), result|
      (result[campaign_id] ||= {})[status] = count
    end
  end

  # { campaign_id => { conversation_id => [status, error_code] } } for queued
  # message recipients only.
  def delivery
    @delivery ||= begin
      ids = @campaigns.select(&:kind_message?).map(&:id)
      rows = ids.empty? ? [] : delivery_rows(ids)
      rows.each_with_object({}) do |(campaign_id, conversation_id, status, error_code), result|
        (result[campaign_id] ||= {})[conversation_id] = [status, error_code]
      end
    end
  end

  def delivery_rows(campaign_ids)
    CrmOutboundMessage.joins(QUEUED_RECIPIENTS_JOIN)
                      .where(source_type: CrmCampaign::OUTBOUND_SOURCE, source_id: campaign_ids)
                      .group('crm_outbound_messages.source_id', 'crm_outbound_messages.conversation_id')
                      .pluck(Arel.sql('crm_outbound_messages.source_id'), Arel.sql('crm_outbound_messages.conversation_id'),
                             Arel.sql(STATUS_SQL), Arel.sql(ERROR_SQL))
  end
end
