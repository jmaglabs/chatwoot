require 'rails_helper'

RSpec.describe Crm::Campaigns::Audience do
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:open_stage) { funnel.stages.first }
  let(:lost_stage) { funnel.stages.find(&:lost?) }

  def card(stage: open_stage, conversation: create(:conversation, account: account, inbox: inbox), **attrs)
    create(:crm_task, funnel: funnel, stage: stage, account: account, conversation: conversation, contact: conversation&.contact,
                      closed_at: stage.open? ? nil : Time.current, **attrs)
  end

  it 'reaches the open cards of the funnel that have a conversation' do
    first = card
    second = card(stage: funnel.stages.second)
    card(stage: lost_stage)
    card(conversation: nil)
    create(:crm_task, funnel: create(:crm_funnel, account: account), conversation: create(:conversation, account: account))

    audience = described_class.new(account, funnel_id: funnel.id)

    expect(audience.error).to be_nil
    expect(audience.count).to eq(2)
    expect(audience.recipients).to eq([
                                        { crm_task_id: first.id, conversation_id: first.conversation_id, contact_id: first.conversation.contact_id },
                                        { crm_task_id: second.id, conversation_id: second.conversation_id,
                                          contact_id: second.conversation.contact_id }
                                      ])
  end

  it 'counts once each contact that asked to stop, for everything or for marketing' do
    first = card
    second = card
    card
    create(:crm_contact_opt_out, contact: first.contact)
    create(:whatsapp_marketing_preference, contact: first.contact)
    create(:whatsapp_marketing_preference, contact: second.contact)

    expect(described_class.new(account, funnel_id: funnel.id).opted_out_count).to eq(2)
  end

  it 'counts who is in the blacklist among those who get nothing' do
    ContactBlacklist.add!(card.contact)
    card

    expect(described_class.new(account, funnel_id: funnel.id).opted_out_count).to eq(1)
  end

  it 'reaches closed cards when their stage is chosen' do
    card
    lost = card(stage: lost_stage)

    audience = described_class.new(account, funnel_id: funnel.id, stage_ids: [lost_stage.id])

    expect(audience.recipients.pluck(:crm_task_id)).to eq([lost.id])
  end

  it 'filters by inbox and by conversation label' do
    other_inbox = create(:inbox, account: account)
    tagged = card
    tagged.conversation.update_labels(['vip'])
    create(:label, account: account, title: 'vip')
    card
    in_other_inbox = card(conversation: create(:conversation, account: account, inbox: other_inbox))

    expect(described_class.new(account, funnel_id: funnel.id, inbox_ids: [other_inbox.id]).recipients.pluck(:crm_task_id))
      .to eq([in_other_inbox.id])
    expect(described_class.new(account, funnel_id: funnel.id, label: 'vip').recipients.pluck(:crm_task_id)).to eq([tagged.id])
  end

  it 'reaches each contact once, through its most recently active conversation' do
    contact = create(:contact, account: account)
    old = card(conversation: create(:conversation, account: account, inbox: inbox, contact: contact, last_activity_at: 3.days.ago))
    recent = card(conversation: create(:conversation, account: account, inbox: inbox, contact: contact, last_activity_at: 1.hour.ago))

    audience = described_class.new(account, funnel_id: funnel.id)

    expect(audience.count).to eq(1)
    expect(audience.recipients.pluck(:crm_task_id)).to eq([recent.id])
    expect(audience.recipients.pluck(:crm_task_id)).not_to include(old.id)
  end

  it 'shows a sample and how many contacts opted out, creating nothing' do
    cards = Array.new(3) { card }
    create(:crm_contact_opt_out, contact: cards.first.conversation.contact)

    audience = described_class.new(account, funnel_id: funnel.id)

    expect do
      expect(audience.sample(2).size).to eq(2)
      expect(audience.opted_out_count).to eq(1)
    end.not_to change(CrmCampaignRecipient, :count)
  end

  it 'reports the first problem of the filter and reaches nobody' do
    other_account_funnel = create(:crm_funnel, :with_stages)

    expect(described_class.new(account, {}).error).to eq('funnel_required')
    expect(described_class.new(account, funnel_id: other_account_funnel.id).error).to eq('funnel_required')
    expect(described_class.new(account, funnel_id: funnel.id, stage_ids: [other_account_funnel.stages.first.id]).error).to eq('stages_invalid')
    expect(described_class.new(account, funnel_id: funnel.id, inbox_ids: ['x']).error).to eq('inboxes_invalid')
    expect(described_class.new(account, funnel_id: funnel.id, label: 'nada').error).to eq('label_invalid')

    invalid = described_class.new(account, funnel_id: other_account_funnel.id)
    expect([invalid.count, invalid.recipients, invalid.sample.to_a, invalid.opted_out_count]).to eq([0, [], [], 0])
  end

  it 'normalizes the filter to known keys with integer ids' do
    expect(described_class.normalize('funnel_id' => '4', 'stage_ids' => %w[1 1 2], 'label' => ' vip ', 'other' => true))
      .to eq('funnel_id' => 4, 'stage_ids' => [1, 2], 'inbox_ids' => [], 'label' => 'vip')
    expect(described_class.normalize('stage_ids' => 'x')['stage_ids']).to be_nil
    expect(described_class.normalize(nil)).to eq('funnel_id' => nil, 'stage_ids' => [], 'inbox_ids' => [], 'label' => nil)
  end
end
