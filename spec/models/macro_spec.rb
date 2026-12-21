require 'rails_helper'

RSpec.describe Macro do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  after do
    Current.user = nil
    Current.account = nil
  end

  describe 'associations' do
    it { is_expected.to belong_to(:account) }
  end

  describe 'shortcut' do
    def macro(short_code, **attrs)
      FactoryBot.build(:macro, account: account, created_by: admin, updated_by: admin, short_code: short_code, **attrs)
    end

    it 'is optional, and a blank one is saved as none' do
      expect(macro(nil)).to be_valid
      blank = macro('   ')
      blank.save!
      expect(blank.reload.short_code).to be_nil
    end

    it 'keeps the format of a canned response shortcut, trimmed' do
      saved = macro('  fim ')
      saved.save!
      expect(saved.reload.short_code).to eq('fim')

      short = macro('f')
      expect(short).not_to be_valid
      expect(short.errors[:short_code]).to eq([I18n.t('macros.short_code.too_short', count: 2)])
    end

    it 'is one per account whatever its case, and a canned response or another account may share it' do
      macro('fim').save!
      create(:canned_response, account: account, short_code: 'Fim2')
      other_account = create(:account)

      taken = macro('FIM')
      expect(taken).not_to be_valid
      expect(taken.errors[:short_code]).to eq([I18n.t('macros.short_code.taken')])
      expect(macro('fim2')).to be_valid
      expect(FactoryBot.build(:macro, account: other_account, short_code: 'fim')).to be_valid
    end

    it 'lets a macro keep its own shortcut when it changes' do
      saved = macro('fim')
      saved.save!
      saved.name = 'Outro nome'
      expect(saved).to be_valid
    end

    it 'is unique in the database too, for two saves at the same time' do
      macro('fim').save!
      expect { macro('FIM').save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
      expect { 2.times { macro(nil).save! } }.not_to raise_error
    end
  end

  describe 'validations' do
    it 'validation action name' do
      macro = FactoryBot.build(:macro, account: account, created_by: admin, updated_by: admin, actions: [{ action_name: :update_last_seen }])
      expect(macro).not_to be_valid
      expect(macro.errors.full_messages).to eq(['Actions Macro execution actions update_last_seen not supported.'])
    end

    describe 'wait for silence' do
      let(:resolve) { { 'action_name' => 'resolve_conversation', 'action_params' => [] } }

      def macro_with(*actions)
        FactoryBot.build(:macro, account: account, created_by: admin, updated_by: admin, actions: actions)
      end

      def wait(*params)
        { 'action_name' => 'wait_for_silence', 'action_params' => params }
      end

      it 'accepts a time from 1 minute to 90 days' do
        expect(macro_with(wait('1', 'minutes'), resolve)).to be_valid
        expect(macro_with(wait('90', 'days'), resolve)).to be_valid
      end

      it 'refuses an invalid time' do
        [wait, wait('0', 'hours'), wait('91', 'days'), wait('2', 'weeks')].each do |step|
          macro = macro_with(step, resolve)
          expect(macro).not_to be_valid
          expect(macro.errors[:actions]).to eq(['The time of silence must be from 1 minute to 90 days.'])
        end
      end

      it 'refuses a wait with nothing after it' do
        macro = macro_with(resolve, wait('2', 'hours'))
        expect(macro).not_to be_valid
        expect(macro.errors[:actions]).to eq(['Add what the macro does after the time of silence.'])
      end
    end
  end

  describe '#set_visibility' do
    let(:agent) { create(:user, account: account, role: :agent) }
    let(:macro) { create(:macro, account: account, created_by: admin, updated_by: admin, actions: []) }

    context 'when user is administrator' do
      it 'set visibility with params' do
        expect(macro.visibility).to eq('personal')

        macro.set_visibility(admin, { visibility: :global })

        expect(macro.visibility).to eq('global')

        macro.set_visibility(admin, { visibility: :personal })

        expect(macro.visibility).to eq('personal')
      end
    end

    context 'when user is agent' do
      it 'set visibility always to agent' do
        Current.user = agent
        Current.account = account

        expect(macro.visibility).to eq('personal')

        macro.set_visibility(agent, { visibility: :global })

        expect(macro.visibility).to eq('personal')
      end
    end
  end

  describe '#with_visibility' do
    let(:agent_1) { create(:user, account: account, role: :agent) }
    let(:agent_2) { create(:user, account: account, role: :agent) }

    before do
      create(:macro, account: account, created_by: admin, updated_by: admin, visibility: :global, actions: [])
      create(:macro, account: account, created_by: admin, updated_by: admin, visibility: :global, actions: [])
      create(:macro, account: account, created_by: admin, updated_by: admin, visibility: :personal, actions: [])
      create(:macro, account: account, created_by: admin, updated_by: admin, visibility: :personal, actions: [])
      create(:macro, account: account, created_by: agent_1, updated_by: agent_1, visibility: :personal, actions: [])
      create(:macro, account: account, created_by: agent_1, updated_by: agent_1, visibility: :personal, actions: [])
      create(:macro, account: account, created_by: agent_2, updated_by: agent_2, visibility: :personal, actions: [])
      create(:macro, account: account, created_by: agent_2, updated_by: agent_2, visibility: :personal, actions: [])
      create(:macro, account: account, created_by: agent_2, updated_by: agent_2, visibility: :personal, actions: [])
    end

    context 'when user is administrator' do
      it 'return all macros in account' do
        Current.user = admin
        Current.account = account

        macros = account.macros.global.or(account.macros.personal.where(created_by_id: admin.id))

        expect(described_class.with_visibility(admin, {}).count).to eq(macros.count)
      end
    end

    context 'when user is agent' do
      it 'return all macros in account and created_by user' do
        Current.user = agent_2
        Current.account = account

        macros_for_agent_2 = account.macros.global.count + agent_2.macros.personal.count
        expect(described_class.with_visibility(agent_2, {}).count).to eq(macros_for_agent_2)

        Current.user = agent_1

        macros_for_agent_1 = account.macros.global.count + agent_1.macros.personal.count
        expect(described_class.with_visibility(agent_1, {}).count).to eq(macros_for_agent_1)
      end
    end
  end

  describe '#associations' do
    let(:agent) { create(:user, account: account, role: :agent) }
    let!(:global_macro) { FactoryBot.create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :global, actions: []) }
    let!(:personal_macro) { FactoryBot.create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :personal, actions: []) }

    context 'when you delete the author' do
      it 'nullify the created_by column' do
        expect(global_macro.created_by).to eq(agent)
        expect(global_macro.updated_by).to eq(agent)
        expect(personal_macro.created_by).to eq(agent)
        expect(personal_macro.updated_by).to eq(agent)

        personal_macro_id = personal_macro.id
        agent.destroy!

        expect(global_macro.reload.created_by).to be_nil
        expect(global_macro.reload.updated_by).to be_nil
        expect(described_class.find_by(id: personal_macro_id)).to be_nil
      end
    end
  end
end
