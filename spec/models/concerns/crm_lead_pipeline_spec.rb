require 'rails_helper'

RSpec.describe CrmLeadPipeline do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:mark) { create(:crm_lead_mark, account: account) }
  let(:changes) { CrmLeadChange.where(contact_id: mark.contact_id).order(:id) }

  it 'starts new and without temperature' do
    expect(mark).to have_attributes(status: 'new', temperature: nil, status_changed_at: mark.marked_at)
  end

  it 'writes one line of history per real change' do
    mark.change_status!('contacted', user: user)
    mark.change_status!('contacted', user: user)
    mark.change_temperature!('hot', user: user)
    mark.change_temperature!('', user: user)

    expect(changes.pluck(:field, :from_value, :to_value, :user_id)).to eq(
      [['status', 'new', 'contacted', user.id], ['temperature', nil, 'hot', user.id], ['temperature', 'hot', nil, user.id]]
    )
  end

  it 'tells a temperature set by the system from one set by a person and restarts the count' do
    travel_to(2.days.ago) { mark.change_temperature!('hot', reason: 'auto_message', user: user) }
    expect(mark.reload).to have_attributes(temperature_auto: true, temperature_clock: be_within(1.minute).of(2.days.ago))
    expect(changes.last).to have_attributes(user_id: nil, reason: 'auto_message')

    mark.change_temperature!('warm', user: user)
    expect(mark.reload).to have_attributes(temperature_auto: false, temperature_clock: be_within(1.minute).of(Time.current))
    expect(changes.last).to have_attributes(user_id: user.id, reason: nil)
  end

  it 'asks for the reason of a loss and forgets it when the lead opens again' do
    expect { mark.change_status!('lost', user: user) }.to raise_error(ActiveRecord::RecordInvalid)
    expect { mark.reload.change_status!('lost', user: user, lost_reason: 'other') }.to raise_error(ActiveRecord::RecordInvalid)

    mark.reload.change_status!('lost', user: user, lost_reason: 'other', lost_reason_text: ' Mudou  de cidade ')
    expect(mark).to have_attributes(status: 'lost', lost_reason_text: 'Mudou de cidade')
    mark.change_status!('lost', user: user, lost_reason: 'price')
    expect(changes.pluck(:reason)).to eq(%w[other price])

    mark.change_status!('qualified', user: user)
    expect(mark).to have_attributes(status: 'qualified', lost_reason: nil, lost_reason_text: nil)
  end

  it 'reopens a lost lead that someone marks again, and keeps a customer' do
    mark.change_status!('lost', lost_reason: 'price')
    CrmLeadMark.unmark!(mark.contact, user)
    expect(CrmLeadMark.mark_manually!(mark.contact, user)).to have_attributes(active: true, status: 'new')

    mark.reload.change_status!('customer')
    CrmLeadMark.unmark!(mark.contact, user)
    expect(CrmLeadMark.mark_manually!(mark.contact, user).status).to eq('customer')
  end

  it 'tells the account webhooks' do
    create(:webhook, account: account, subscriptions: ['crm_lead_updated'])
    mark.change_status!('lost', user: user, lost_reason: 'price')

    payload = nil
    allow(WebhookJob).to receive(:perform_later) { |_url, body, *| payload = body }
    WebhookListener.instance.crm_lead_updated(Events::Base.new('crm.lead_updated', Time.zone.now, lead_change: changes.last))

    expect(payload).to include(event: 'crm_lead_updated', lead: { active: true, status: 'lost', temperature: nil })
    expect(payload[:change]).to include(field: 'status', from: 'new', to: 'lost', reason: 'price')
    expect(payload.dig(:contact, :id)).to eq(mark.contact_id)
  end
end
