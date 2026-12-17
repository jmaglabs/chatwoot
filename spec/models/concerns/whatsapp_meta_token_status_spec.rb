require 'rails_helper'

RSpec.describe WhatsappMetaTokenStatus do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }

  it 'asks for reconnection and emails the administrators once' do
    expect do
      2.times { channel.meta_token_rejected! }
    end.to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer, :whatsapp_disconnect).once

    expect(channel).to be_meta_token_rejected
    expect(channel).to be_reauthorization_required
  end

  it 'drops the mark when a call works again' do
    channel.meta_token_rejected!

    channel.meta_token_accepted!

    expect(channel).not_to be_meta_token_rejected
    expect(channel).not_to be_reauthorization_required
  end

  it 'leaves other reconnect reasons alone when a call works' do
    channel.prompt_reauthorization!

    channel.meta_token_accepted!

    expect(channel).to be_reauthorization_required
  end

  it 'drops the mark when the inbox is saved with a new token' do
    channel.meta_token_rejected!

    channel.reauthorized!

    expect(channel).not_to be_meta_token_rejected
    expect(channel).not_to be_reauthorization_required
  end
end
