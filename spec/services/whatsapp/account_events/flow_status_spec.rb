require 'rails_helper'

RSpec.describe Whatsapp::AccountEvents::FlowStatus do
  include ActiveJob::TestHelper

  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let!(:flow) { create(:whatsapp_flow, inbox: channel.inbox, flow_id: '900', name: 'Cadastro teste') }
  let(:now) { Time.zone.at(1_790_000_000) }
  let(:mail) { have_enqueued_mail(AdministratorNotifications::WhatsappAccountMailer, :notice) }

  before do
    channel.account.enable_features!(:whatsapp_flows)
    channel.update_columns(provider_config: channel.provider_config.merge('business_account_id' => 'waba-1')) # rubocop:disable Rails/SkipsModelValidations
    travel_to(now + 1.hour)
  end

  def receive_status(old_status, new_status, at: now, to: channel, **attrs)
    value = { event: 'FLOW_STATUS_CHANGE', flow_id: '900', old_status: old_status, new_status: new_status }.merge(attrs)
    payload = { object: 'whatsapp_business_account', entry: [{ id: 'waba-1', time: at.to_i, changes: [{ field: 'flows', value: value }] }] }
    Whatsapp::AccountEvents::Processor.new(channel: to.reload, payload: payload).perform
  end

  def notice
    WhatsappAccountNotice.find_by(subject: 'flow:900:status')
  end

  it 'updates the list and warns once when Meta blocks a Flow', :aggregate_failures do
    expect { 2.times { receive_status('PUBLISHED', 'BLOCKED') } }.to mail.once

    expect(flow.reload.status).to eq('BLOCKED')
    expect(notice).to have_attributes(kind: 'flow_blocked', active: true)
    expect(notice.text.title).to include('Cadastro teste')
  end

  it 'warns again for each step of the recovery', :aggregate_failures do
    receive_status('PUBLISHED', 'BLOCKED')
    expect { receive_status('BLOCKED', 'THROTTLED', at: now + 1.minute) }.to mail.once
    expect(notice.kind).to eq('flow_throttled')
    expect { receive_status('THROTTLED', 'PUBLISHED', at: now + 2.minutes) }.to mail.once
    expect(notice).to have_attributes(kind: 'flow_released', active: true)
    expect(flow.reload.status).to eq('PUBLISHED')
  end

  it 'only updates the list when a draft is published', :aggregate_failures do
    flow.update!(status: 'DRAFT')
    expect { receive_status('DRAFT', 'PUBLISHED') }.not_to mail
    expect(flow.reload.status).to eq('PUBLISHED')
    expect(notice.active).to be(false)
  end

  it 'e-mails a deprecation made at Meta, not one made on the Flow screen', :aggregate_failures do
    expect { receive_status('PUBLISHED', 'DEPRECATED') }.to mail.once
    WhatsappAccountNotice.delete_all
    expect { receive_status('PUBLISHED', 'DEPRECATED') }.not_to mail
  end

  it 'ignores an event older than the last one' do
    receive_status('THROTTLED', 'PUBLISHED')
    receive_status('PUBLISHED', 'THROTTLED', at: now - 1.minute)
    expect(flow.reload.status).to eq('PUBLISHED')
  end

  it 'ignores a Flow deleted in Chatwoot, other events and unknown statuses', :aggregate_failures do
    receive_status('PUBLISHED', 'SOMETHING_NEW')
    receive_status('PUBLISHED', 'BLOCKED', event: 'ENDPOINT_LATENCY')
    flow.update!(removed_at: 1.day.ago)
    receive_status('PUBLISHED', 'BLOCKED')

    expect(flow.reload.status).to eq('PUBLISHED')
    expect(notice).to be_nil
  end

  it 'ignores everything when the Flows module is off' do
    channel.account.disable_features!(:whatsapp_flows)
    receive_status('PUBLISHED', 'BLOCKED')
    expect(notice).to be_nil
  end

  it 'copies a Flow the inbox does not know yet, without creating contact, conversation or message', :aggregate_failures do
    counts = -> { [Contact.count, Conversation.count, Message.count] }
    expect { receive_status(nil, 'DRAFT', flow_id: '901') }
      .to have_enqueued_job(Whatsapp::Flows::CopyJob).with(channel.inbox, '901').and(not_change(&counts))
  end

  it 'never touches the same Flow id of another Chatwoot account' do
    other = create(:whatsapp_flow, flow_id: '900', name: 'De outra conta')
    receive_status('PUBLISHED', 'BLOCKED')
    expect(other.reload.status).to eq('PUBLISHED')
  end

  it 'updates both inboxes of the same WhatsApp account with one e-mail', :aggregate_failures do
    sibling = create(:channel_whatsapp, account: channel.account, provider: 'whatsapp_cloud', phone_number: '+5511900000077',
                                        sync_templates: false, validate_provider_config: false)
    copy = create(:whatsapp_flow, inbox: sibling.inbox, flow_id: '900')
    expect { [channel, sibling].each { |item| receive_status('PUBLISHED', 'BLOCKED', to: item) } }.to mail.once
    expect([flow.reload.status, copy.reload.status]).to all(eq('BLOCKED'))
  end
end
