require 'rails_helper'

RSpec.describe CrmSendSetting do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  describe 'defaults' do
    it 'starts with the default keywords, detection on and not paused' do
      settings = described_class.for(account)

      expect(settings).to be_new_record
      expect(settings).to have_attributes(opt_out_keywords: %w[SAIR PARAR STOP CANCELAR], opt_out_enabled: true, paused: false)
    end

    it 'returns the saved row when there is one' do
      saved = create(:crm_send_setting, account: account, opt_out_keywords: ['CHEGA'])

      expect(described_class.for(account)).to eq(saved)
    end
  end

  describe 'keyword validation' do
    it 'upper-cases, squishes and removes blank and duplicate keywords' do
      settings = create(:crm_send_setting, account: account, opt_out_keywords: [' sair ', 'SAÍR', '', 'não  quero', 'Stop!'])

      expect(settings.opt_out_keywords).to eq(['SAIR', 'NÃO QUERO', 'STOP!'])
    end

    it 'allows an empty list' do
      expect(build(:crm_send_setting, account: account, opt_out_keywords: [])).to be_valid
    end

    it 'refuses keywords without letters or numbers' do
      settings = build(:crm_send_setting, account: account, opt_out_keywords: ['!!!'])

      expect(settings).not_to be_valid
      expect(settings.errors[:opt_out_keywords]).to be_present
    end

    it 'refuses too many or too long keywords' do
      expect(build(:crm_send_setting, account: account, opt_out_keywords: (1..31).map { |n| "PALAVRA#{n}" })).not_to be_valid
      expect(build(:crm_send_setting, account: account, opt_out_keywords: ['A' * 61])).not_to be_valid
    end

    it 'keeps a single row per account' do
      create(:crm_send_setting, account: account)

      expect(build(:crm_send_setting, account: account)).not_to be_valid
    end
  end

  describe '#pause and #resume' do
    let(:now) { Time.utc(2026, 12, 16, 12, 0, 0) }

    around { |example| travel_to(now) { example.run } }

    it 'records who paused, when and why' do
      settings = described_class.for(account)
      settings.pause(user: admin, reason: '  Mensagem errada  ')
      settings.save!

      expect(settings.reload).to have_attributes(paused: true, paused_at: now, paused_by: admin, pause_reason: 'Mensagem errada')
      expect(described_class.paused?(account)).to be(true)
      expect(described_class.paused?(account.id)).to be(true)
    end

    it 'keeps the first pause author and time when paused again' do
      settings = create(:crm_send_setting, account: account, paused: true, paused_at: 1.hour.ago, paused_by: admin)
      other = create(:user, account: account, role: :administrator)

      settings.pause(user: other, reason: 'Novo motivo')

      expect(settings).to have_attributes(paused_by: admin, paused_at: 1.hour.ago, pause_reason: 'Novo motivo')
    end

    it 'clears everything on resume' do
      settings = create(:crm_send_setting, account: account, paused: true, paused_at: now, paused_by: admin, pause_reason: 'Teste')
      settings.resume
      settings.save!

      expect(settings.reload).to have_attributes(paused: false, paused_at: nil, paused_by: nil, pause_reason: nil)
      expect(described_class.paused?(account)).to be(false)
    end

    it 'is not paused without a row' do
      expect(described_class.paused?(account)).to be(false)
    end
  end

  describe '.opt_out_keyword' do
    it 'uses the default keywords without a row' do
      expect(described_class.opt_out_keyword(account, 'Parar')).to eq('PARAR')
    end

    it 'uses the configured keywords' do
      create(:crm_send_setting, account: account, opt_out_keywords: ['CHEGA'])

      expect(described_class.opt_out_keyword(account, 'chega!')).to eq('CHEGA')
      expect(described_class.opt_out_keyword(account, 'sair')).to be_nil
    end

    it 'returns nil when detection is off' do
      create(:crm_send_setting, account: account, opt_out_enabled: false)

      expect(described_class.opt_out_keyword(account, 'sair')).to be_nil
    end
  end
end
