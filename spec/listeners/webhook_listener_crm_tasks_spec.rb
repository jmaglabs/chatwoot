require 'rails_helper'

describe WebhookListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let!(:task) { create(:crm_task, funnel: funnel, stage: funnel.stages.first, conversation: conversation) }
  let!(:webhook) { create(:webhook, account: account, url: 'https://example.com/crm', subscriptions: %w[crm_task_created crm_task_stage_changed]) }

  before { create(:webhook, account: account, url: 'https://example.com/other', subscriptions: %w[conversation_created]) }

  def expected_payload(event, previous_stage: nil)
    {
      event: event,
      account: account.webhook_data,
      task: task.webhook_data,
      funnel: { id: funnel.id, name: funnel.name },
      previous_stage: previous_stage,
      current_stage: task.stage.push_event_data,
      conversation: { id: conversation.id, display_id: conversation.display_id, inbox_id: conversation.inbox_id, status: 'open' },
      contact: conversation.contact.webhook_data
    }
  end

  describe '#crm_task_created' do
    it 'delivers the card to subscribed account webhooks only' do
      expect(WebhookJob).to receive(:perform_later).with(
        webhook.url, expected_payload('crm_task_created'), :account_webhook, secret: webhook.secret, delivery_id: instance_of(String)
      ).once

      listener.crm_task_created(Events::Base.new('crm.task_created', Time.zone.now, task: task))
    end

    it 'sends nothing without subscriptions' do
      webhook.update!(subscriptions: %w[conversation_created])
      expect(WebhookJob).not_to receive(:perform_later)

      listener.crm_task_created(Events::Base.new('crm.task_created', Time.zone.now, task: task))
    end
  end

  describe '#crm_task_stage_changed' do
    it 'delivers the previous and current stage' do
      previous = funnel.stages.first.push_event_data
      task.update!(stage: funnel.won_stage)
      expect(WebhookJob).to receive(:perform_later).with(
        webhook.url, expected_payload('crm_task_stage_changed', previous_stage: previous), :account_webhook,
        secret: webhook.secret, delivery_id: instance_of(String)
      ).once

      listener.crm_task_stage_changed(Events::Base.new('crm.task_stage_changed', Time.zone.now, task: task, previous_stage: previous))
    end
  end

  it 'accepts the new events as webhook subscriptions' do
    expect(Webhook::ALLOWED_WEBHOOK_EVENTS).to include('crm_task_created', 'crm_task_stage_changed')
  end
end
