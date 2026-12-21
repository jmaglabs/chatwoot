require 'rails_helper'

RSpec.describe SharedAttachments do
  def kinds(channel_class, **attributes)
    described_class.kinds_for(Inbox.new(channel: channel_class.new(**attributes)))
  end

  # Same table as shareKindsFor, in SharedAttachments/specs/helpers.spec.js.
  it 'offers only what each channel sends natively' do
    %w[whatsapp_cloud waha evolution uazapi zapi].each do |provider|
      expect(kinds(Channel::Whatsapp, provider: provider)).to eq(%w[location contact])
    end
    expect(kinds(Channel::Telegram)).to eq(%w[location contact])
    expect(kinds(Channel::Line)).to eq(%w[location])
    expect(kinds(Channel::TwilioSms, medium: :whatsapp)).to eq(%w[location])

    expect(kinds(Channel::Whatsapp, provider: 'default')).to eq([])
    expect(kinds(Channel::TwilioSms, medium: :sms)).to eq([])
    [Channel::WebWidget, Channel::Api, Channel::Email, Channel::FacebookPage, Channel::Instagram, Channel::Sms].each do |channel|
      expect(kinds(channel)).to eq([])
    end
  end
end
