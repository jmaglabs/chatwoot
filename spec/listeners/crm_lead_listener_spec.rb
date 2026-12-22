require 'rails_helper'

describe CrmLeadListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:contact) { conversation.contact }
  let(:mark) { CrmLeadMark.find_by(contact_id: contact.id) }

  def event(name, data)
    Events::Base.new(name, Time.zone.now, data)
  end

  def receive_message(content = 'Oi', **attributes)
    message = create(:message, { account: account, conversation: conversation, inbox: conversation.inbox, sender: contact,
                                 message_type: :incoming, content: content }.merge(attributes))
    listener.message_created(event('message.created', message: message.reload))
  end

  # Runs the block and hands the real update event to the listener.
  def with_events(method, name)
    events = []
    allow(Rails.configuration.dispatcher).to receive(:dispatch) { |*args| events << args }
    yield
    events.select { |args| args.first == name }.each { |args| listener.public_send(method, event(name, args.last)) }
  end

  it 'is wired to the async dispatcher' do
    expect(AsyncDispatcher.new.listeners).to include(listener)
  end

  describe 'WhatsApp ad' do
    let(:referral) { { source_type: 'ad', source_id: '123', headline: 'Promo' } }

    it 'marks only who came from an ad' do
      create(:crm_lead_rule, account: account)

      receive_message
      expect(CrmLeadMark.count).to eq(0)
      receive_message('Vi o anúncio', content_attributes: { referral: referral })

      expect(mark).to have_attributes(active: true, origin: 'rule')
    end

    it 'keeps the headline of the ad in the origin' do
      create(:crm_lead_rule, account: account, name: 'Anúncios')

      receive_message('Vi o anúncio', content_attributes: { referral: referral })

      expect(mark.origin_name).to eq('Anúncios · Promo')
      mark.rule.update!(name: 'Campanhas')
      expect(mark.reload.origin_label).to eq('Campanhas · Promo')
    end

    it 'ignores rules that are off and rules of other accounts' do
      create(:crm_lead_rule, account: account, active: false)
      create(:crm_lead_rule)

      expect { receive_message('Oi', content_attributes: { referral: referral }) }.not_to change(CrmLeadMark, :count)
    end

    it 'ignores agent messages' do
      create(:crm_lead_rule, account: account)
      agent = create(:user, account: account)

      expect { receive_message('Oi', message_type: :outgoing, sender: agent, content_attributes: { referral: referral }) }
        .not_to change(CrmLeadMark, :count)
    end

    it 'does not mark again who was unmarked by hand' do
      create(:crm_lead_rule, account: account)
      CrmLeadMark.mark_manually!(contact, nil)
      CrmLeadMark.unmark!(contact, nil)

      receive_message('Oi', content_attributes: { referral: referral })

      expect(mark.active).to be false
    end
  end

  describe 'inbox' do
    it 'marks on the first message of the contact in the inbox, not on later ones' do
      receive_message
      create(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: conversation.inbox)
      receive_message('de novo')
      expect(CrmLeadMark.count).to eq(0)

      newcomer = create(:conversation, account: account, inbox: conversation.inbox)
      receive_message('Oi', conversation: newcomer, sender: newcomer.contact)

      expect(CrmLeadMark.pluck(:contact_id)).to eq([newcomer.contact_id])
    end

    it 'ignores other inboxes' do
      create(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: create(:inbox, account: account))

      expect { receive_message }.not_to change(CrmLeadMark, :count)
    end
  end

  describe 'first message' do
    before { create(:crm_lead_rule, account: account, condition_type: 'first_message', keyword: 'Orçamento') }

    it 'marks when the first message has the text, in any case' do
      receive_message('Quero um ORÇAMENTO, por favor')

      expect(mark).to be_active
    end

    it 'ignores the text in later messages' do
      receive_message('Oi')
      receive_message('Quero um orçamento')

      expect(mark).to be_nil
    end
  end

  describe 'label' do
    let(:label) { create(:label, account: account, title: 'interessado') }

    before { create(:crm_lead_rule, account: account, condition_type: 'label', label: label) }

    it 'marks when the label is added to the contact' do
      with_events(:contact_updated, 'contact.updated') { contact.add_labels(['interessado']) }

      expect(mark).to be_active
    end

    it 'marks when the label is added to a conversation of the contact' do
      with_events(:conversation_updated, 'conversation.updated') { conversation.add_labels(['interessado']) }

      expect(mark).to be_active
    end

    it 'ignores other labels and other changes' do
      create(:label, account: account, title: 'vip')

      with_events(:contact_updated, 'contact.updated') do
        contact.add_labels(['vip'])
        contact.update!(name: 'Outro nome')
      end

      expect(mark).to be_nil
    end

    it 'ignores the swap made when another label is renamed' do
      old = create(:label, account: account, title: 'antiga')
      contact.add_labels(['antiga'])
      label.destroy!
      old.update!(title: 'renomeada')
      create(:crm_lead_rule, account: account, condition_type: 'label', label: old)

      with_events(:contact_updated, 'contact.updated') do
        Labels::UpdateService.new(new_label_title: 'renomeada', old_label_title: 'antiga', account_id: account.id).perform
      end

      expect(contact.reload.label_list).to eq(['renomeada'])
      expect(mark).to be_nil
    end
  end

  describe 'automatic temperature' do
    it 'makes a lead hot when the contact writes, right after a rule marks it' do
      create(:crm_lead_rule, account: account, condition_type: 'first_message', keyword: 'oi')

      receive_message

      expect(mark).to have_attributes(temperature: 'hot', temperature_auto: true, last_contact_message_at: be_present)
    end

    it 'leaves an outgoing message out' do
      lead = create(:crm_lead_mark, account: account, contact: contact)
      message = create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing)
      listener.message_created(event('message.created', message: message))

      expect(lead.reload.temperature).to be_nil
    end
  end

  describe 'lead source' do
    let(:source) { create(:crm_lead_source, :active, account: account, name: 'Site') }
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }

    def receive_lead(lead_source, test: false)
      listener.crm_lead_received(event('crm.lead_received', lead_source: lead_source, contact: contact, conversation: nil, test: test))
    end

    it 'marks the contact received by the source, with the rule that acted on it' do
      rule = create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source, funnel: funnel)

      expect { receive_lead(source) }.not_to change(CrmTask, :count)

      expect(mark).to have_attributes(origin: 'lead_source', lead_source_id: source.id, rule_id: rule.id, origin_name: 'Site')
    end

    it 'marks the contact even when no rule acts on the source, and makes it hot' do
      receive_lead(source)

      expect(mark).to have_attributes(origin: 'lead_source', lead_source_id: source.id, rule_id: nil, temperature: 'hot')
    end

    it 'ignores test leads and keeps an earlier mark' do
      receive_lead(source, test: true)
      expect(CrmLeadMark.count).to eq(0)

      CrmLeadMark.mark_manually!(contact, nil)
      receive_lead(source)
      expect(mark.origin).to eq('manual')
    end
  end

  describe 'card' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }

    it 'creates a card in the chosen stage, linked to the conversation' do
      create(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: conversation.inbox, funnel: funnel, stage: funnel.stages.second)

      receive_message

      expect(funnel.tasks.sole).to have_attributes(stage_id: funnel.stages.second.id, conversation_id: conversation.id, contact_id: contact.id,
                                                   title: contact.name)
    end

    it 'uses the assignee of the rule and opens the conversation in the chosen inbox, without sending anything' do
      admin = create(:user, account: account, role: :administrator)
      target = create(:channel_api, account: account).inbox
      create(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: conversation.inbox, funnel: funnel,
                             target_inbox: target, assignee: admin)

      receive_message

      task = funnel.tasks.sole
      expect(task.assignee).to eq(admin)
      expect(task.conversation).to have_attributes(inbox_id: target.id, contact_id: contact.id)
      expect(task.conversation.messages.outgoing).to be_empty
    end

    it 'opens the conversation in the chosen inbox even without a funnel' do
      target = create(:channel_api, account: account).inbox
      create(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: conversation.inbox, target_inbox: target)

      expect { receive_message }.to change { Conversation.where(inbox_id: target.id, contact_id: contact.id).count }.by(1)
      expect(CrmTask.count).to eq(0)
    end

    it 'does not repeat a card the conversation already has in the funnel' do
      create(:crm_task, funnel: funnel, stage: funnel.stages.first, conversation: conversation)
      create(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: conversation.inbox, funnel: funnel, stage: funnel.stages.second)

      expect { receive_message }.not_to change(CrmTask, :count)
      expect(mark).to be_active
    end

    it 'creates a card with only the contact when there is no conversation, in the first open stage by default' do
      label = create(:label, account: account, title: 'interessado')
      create(:crm_lead_rule, account: account, condition_type: 'label', label: label, funnel: funnel)

      with_events(:contact_updated, 'contact.updated') { contact.add_labels(['interessado']) }

      expect(funnel.tasks.sole).to have_attributes(conversation_id: nil, contact_id: contact.id, stage_id: funnel.first_open_stage.id)
    end
  end

  it 'uses the oldest rule that matches' do
    first = create(:crm_lead_rule, account: account, condition_type: 'first_message', keyword: 'oi')
    create(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: conversation.inbox)

    receive_message('oi')

    expect(mark.rule_id).to eq(first.id)
  end
end
