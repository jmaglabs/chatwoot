require 'rails_helper'

RSpec.describe Crm::ActivityFeed do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Ana') }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account, name: 'Vendas') }

  def feed(**)
    described_class.new(account: account, **)
  end

  def kinds(events)
    events.map(&:kind)
  end

  describe 'tasks' do
    it 'reads created, moved and won cards with who did it, newest first' do
      task = travel_to(3.hours.ago) do
        Current.user = admin
        create(:crm_task, funnel: funnel, title: 'Proposta ACME')
      end
      travel_to(2.hours.ago) { task.update!(stage: funnel.stages.second) }
      travel_to(1.hour.ago) { task.update!(stage: funnel.stages.find_by(kind: :won)) }

      events = feed(group: 'tasks').page_events

      expect(kinds(events)).to eq(%w[task_won task_moved task_created])
      expect(events.first.data).to include(task_title: 'Proposta ACME', funnel_name: 'Vendas', from_stage: 'Em andamento', to_stage: 'Ganho')
      expect(events.last.actor).to eq(admin)
    ensure
      Current.reset
    end

    it 'reads a card moved to a lost stage as lost' do
      task = create(:crm_task, funnel: funnel)
      task.update!(stage: funnel.stages.find_by(kind: :lost))

      expect(kinds(feed(group: 'tasks').page_events).first).to eq('task_lost')
    end
  end

  describe 'ai' do
    it 'reads the handoff and the return to the AI' do
      handoff = travel_to(2.hours.ago) { create(:crm_ai_handoff, account: account, reason: 'customer_asked') }
      travel_to(1.hour.ago) { handoff.release!(admin) }

      events = feed(group: 'ai').page_events

      expect(kinds(events)).to eq(%w[ai_released ai_handoff])
      expect(events.first.actor).to eq(admin)
      expect(events.last.data).to include(reason: 'customer_asked', conversation_id: handoff.conversation.display_id)
      expect(events.last.data).not_to have_key(:summary)
    end
  end

  describe 'leads' do
    it 'reads marked and unmarked contacts' do
      contact = create(:contact, account: account, name: 'Bia')
      travel_to(2.hours.ago) { CrmLeadMark.mark_manually!(contact, admin) }
      travel_to(1.hour.ago) { CrmLeadMark.unmark!(contact, admin) }

      events = feed(group: 'leads').page_events

      expect(kinds(events)).to eq(%w[lead_unmarked lead_marked])
      expect(events.map(&:actor)).to eq([admin, admin])
      expect(events.first.data).to include(contact_id: contact.id, contact_name: 'Bia', origin: 'manual')
    end

    it 'reads the changes of status and temperature' do
      mark = travel_to(1.day.ago) { create(:crm_lead_mark, account: account) }
      travel_to(2.hours.ago) { mark.change_temperature!('cold', user: admin) }
      travel_to(1.hour.ago) { mark.change_status!('lost', user: admin, lost_reason: 'price') }

      events = feed(group: 'leads').page_events

      expect(kinds(events)).to eq(%w[lead_status_changed lead_temperature_changed lead_marked])
      expect(events.first).to have_attributes(actor: admin, data: include(from: 'new', to: 'lost', reason: 'price', contact_id: mark.contact_id))
    end
  end

  describe 'followups' do
    it 'reads started and ended runs with the reasons' do
      flow = create(:crm_followup_flow, account: account, name: 'Reengajar')
      run = travel_to(2.hours.ago) { create(:crm_followup_run, flow: flow, started_by: admin) }
      travel_to(1.hour.ago) { Crm::Followups::Runner.new(run).cancel!('cancelled_by_agent') }

      events = feed(group: 'followups').page_events

      expect(kinds(events)).to eq(%w[followup_ended followup_started])
      expect(events.first.data).to include(flow_name: 'Reengajar', reason: 'cancelled_by_agent', status: 'cancelled')
      expect(events.last.data).to include(reason: 'manual', conversation_id: run.conversation.display_id)
      expect(events.last.actor).to eq(admin)
    end
  end

  it 'mixes every group by time and ignores an unknown group' do
    travel_to(2.hours.ago) { create(:crm_ai_handoff, account: account) }
    travel_to(1.hour.ago) { create(:crm_lead_mark, account: account) }

    result = feed(group: 'unknown')

    expect(result.group).to be_nil
    expect(kinds(result.page_events)).to eq(%w[lead_marked ai_handoff])
  end

  it 'never shows another account' do
    create(:crm_ai_handoff)
    create(:crm_lead_mark)
    create(:crm_task, funnel: create(:crm_funnel, :with_stages))

    expect(feed.page_events).to be_empty
  end

  it 'pages exactly across the groups' do
    stub_const("#{described_class}::PER_PAGE", 2)
    3.times { |index| travel_to((index + 1).hours.ago) { create(:crm_lead_mark, account: account) } }
    travel_to(150.minutes.ago) { create(:crm_ai_handoff, account: account) }

    first = feed(page: 1)
    second = feed(page: 2)

    expect(kinds(first.page_events)).to eq(%w[lead_marked lead_marked])
    expect(first.more?).to be(true)
    expect(kinds(second.page_events)).to eq(%w[ai_handoff lead_marked])
    expect(second.more?).to be(false)
  end
end
