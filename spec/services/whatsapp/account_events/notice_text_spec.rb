require 'rails_helper'

RSpec.describe Whatsapp::AccountEvents::NoticeText do
  let(:data) do
    { name: 'promo_teste', language: 'pt_BR', reason: 'SCAM', from_quality: 'GREEN', to_quality: 'RED', from_category: 'UTILITY',
      to_category: 'MARKETING', restrictions: ['RESTRICTED_BIZ_INITIATED_MESSAGING'], expires_at: '2026-12-31T12:00:00Z', violation: 'SCAM',
      alert: 'Texto', limit: '2000', previous_limit: 'unlimited' }
  end
  let(:kinds) { I18n.t('whatsapp_account_notices.kinds', locale: :en).keys }

  it 'has the same texts in English and in Brazilian Portuguese, with every value filled in', :aggregate_failures do
    expect(I18n.t('whatsapp_account_notices.kinds', locale: :pt_BR).keys).to eq(kinds)
    %i[en pt_BR].product(kinds).each do |locale, kind|
      I18n.with_locale(locale) do
        text = described_class.new(kind, data)
        expect("#{text.title} #{text.body}").not_to match(/translation missing|%\{/i)
      end
    end
  end

  it 'explains the codes of Meta in plain words', :aggregate_failures do
    I18n.with_locale(:pt_BR) do
      expect(described_class.new('template_rejected', data).body).to include('Motivo: parece golpe.')
      expect(described_class.new('account_restricted', data).body).to include('iniciar conversas com clientes', 'Termina em 31/12/2026.')
      expect(described_class.new('sending_limit_lowered', data).body).to include('até 2.000 clientes', '(antes: sem limite)')
    end
  end

  it 'shows an unknown code as Meta sent it' do
    expect(described_class.new('template_rejected', data.merge(reason: 'NEW_CODE')).body).to include('Reason: new code.')
  end
end
