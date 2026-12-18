require 'rails_helper'

RSpec.describe CrmAdLink do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:link) { create(:crm_ad_link, account: account) }

  def whatsapp_inbox(number)
    create(:channel_whatsapp, account: account, phone_number: number, sync_templates: false, validate_provider_config: false).inbox
  end

  it 'makes an address that nobody guesses and opens the WhatsApp of the inbox with the text and the code' do
    link.update!(inbox: whatsapp_inbox('+5511900000001'), message: "Olá! Quero 50% & frete\ngrátis")

    expect(link.slug).to match(/\A[a-z2-9]{10}\z/)
    expect(link.url).to end_with("/l/#{link.slug}")
    uri = URI.parse(link.whatsapp_url('GABCDEFG'))
    expect([uri.host, uri.path]).to eq(['wa.me', '/5511900000001'])
    expect(Rack::Utils.parse_query(uri.query)).to eq('text' => "Olá! Quero 50% & frete\ngrátis\n\nRef: GABCDEFG")
  end

  it 'takes only a WhatsApp inbox with a number, of the same account' do
    twilio = create(:channel_twilio_sms, :whatsapp, account: account, messaging_service_sid: nil, phone_number: 'whatsapp:+5511900000002').inbox
    expect(build(:crm_ad_link, account: account, inbox: twilio)).to be_valid
    expect(described_class.phone_of(twilio)).to eq('5511900000002')

    [create(:inbox, account: account), create(:crm_ad_link).inbox, nil].each do |inbox|
      invalid = build(:crm_ad_link, account: account, inbox: inbox)
      expect(invalid).not_to be_valid
      expect(invalid.errors.attribute_names).to include(:inbox_id)
    end
  end

  it 'needs the texts, within their limits, and a free place in the account' do
    invalid = build(:crm_ad_link, account: account, inbox: link.inbox, name: ' ', title: 'a' * 101, message: '', description: 'a' * 501)
    expect(invalid).not_to be_valid
    expect(invalid.errors.attribute_names).to contain_exactly(:name, :title, :message, :description)

    stub_const('CrmAdLink::MAX_PER_ACCOUNT', 1)
    expect(build(:crm_ad_link, account: account, inbox: link.inbox)).not_to be_valid
  end

  it 'opens the page only while the ads module is on' do
    expect(described_class.find_open(link.slug)).to eq(link)
    allow(AccountModules).to receive(:enabled?).with(account, 'crm_ads').and_return(false)
    expect(described_class.find_open(link.slug)).to be_nil
    expect(described_class.find_open('outro')).to be_nil
  end
end
