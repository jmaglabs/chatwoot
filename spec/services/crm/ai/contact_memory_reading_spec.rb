require 'rails_helper'

# The AI is faked: no paid call.
RSpec.describe Crm::Ai::ContactMemoryReading do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:contact) { conversation.contact }
  let(:prompts) { [] }
  let(:answers) { [] }
  let(:client) { instance_double(Crm::Ai::Client) }

  before do
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    allow(Crm::Ai::Client).to receive(:new).and_call_original
    allow(Crm::Ai::Client).to receive(:new).with(hash_including(feature: described_class::FEATURE)).and_return(client)
    allow(client).to receive(:chat) do |prompt:, **|
      prompts << prompt
      answers.shift || answer
    end
  end

  def answer(*changes)
    Crm::Ai::Result.success(content: { changes: changes }.to_json, usage: nil)
  end

  def failure(code)
    Crm::Ai::Result.failure(code, usage: nil)
  end

  def says(content, type: :incoming, ago: 0.seconds, **)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: type,
                     content: content, created_at: ago.ago, **)
  end

  def read(message = Message.last)
    described_class.new(Conversation.find(conversation.id), message_id: message.id).perform
  end

  def audio(transcript = nil, **)
    says(nil, **).tap do |message|
      item = message.attachments.new(account: account, file_type: :audio, meta: transcript ? { Crm::AiAgents::Media::TRANSCRIPT => transcript } : {})
      item.file.attach(io: StringIO.new('audio'), filename: 'voz.ogg', content_type: 'audio/ogg')
      item.save!
    end
  end

  def notes
    CrmContactMemory.where(contact: contact).pluck(:content)
  end

  describe '#perform' do
    it 'reads what the customer, a person and the AI said, and saves the note', :aggregate_failures do
      says('Tenho uma padaria em Campinas')
      says('Combinado: visita dia 10/01', type: :outgoing, sender: create(:user, account: account))
      says('Anotei a sua padaria', type: :outgoing).update!(sender: nil)
      says('Cliente difícil', type: :outgoing, private: true, sender: create(:user, account: account))
      answers << answer({ op: 'add', kind: 'fact', note: 'Tem uma padaria em Campinas.' })

      expect(read(conversation.messages.where(private: false).last)).to be_nil

      expect(prompts.sole).to include('Customer: Tenho uma padaria em Campinas', 'Company (person): Combinado: visita dia 10/01',
                                      'Company (AI or automatic): Anotei a sua padaria')
      expect(prompts.sole).not_to include('Cliente difícil')
      expect(CrmContactMemory.sole).to have_attributes(contact: contact, account: account, source: 'ai', kind: 'fact', created_by: nil,
                                                       content: 'Tem uma padaria em Campinas.', source_conversation: conversation)
    end

    it 'reads messages in a row once, with the job of the newest one', :aggregate_failures do
      first = says('Oi')
      second = says('Quero trocar o plano')

      read(first)
      expect(prompts).to be_empty

      read(second)
      read(second)
      expect(prompts.sole).to include('Oi', 'Quero trocar o plano')
    end

    it 'does not leave the message of the customer to an automatic one after it, which asks for no reading', :aggregate_failures do
      first = says('Prefiro ligação à tarde')
      says('Promoção', type: :outgoing, additional_attributes: { campaign_id: 7 })

      read(first)
      expect(prompts.sole).to include('Prefiro ligação à tarde')
    end

    it 'does not wait for the end of a long talk', :aggregate_failures do
      first = says('Oi', ago: 3.minutes)
      last = says('Quero trocar o plano')

      read(first)
      expect(prompts.sole).to include('Quero trocar o plano')

      read(last)
      expect(prompts.size).to eq(1)
    end

    it 'never reads a message again as new, only as what came before', :aggregate_failures do
      says('Tenho uma padaria')
      read
      says('Abro às 6h')
      read

      before, new = prompts.last.split('New messages (oldest first):')
      expect(before).to include('Messages you already read', 'Tenho uma padaria')
      expect(new).to include('Abro às 6h').and(satisfy { |text| text.exclude?('padaria') })
    end

    it 'leaves the history of the account alone when it starts' do
      says('Coisa antiga', ago: 2.days)
      expect(read).to be_nil
      expect(prompts).to be_empty
    end

    it 'waits for an audio to become text, but not forever', :aggregate_failures do
      message = audio
      expect(read(message)).to eq(described_class::BUSY_WAIT)
      expect(prompts).to be_empty

      message.attachments.sole.update!(meta: { Crm::AiAgents::Media::TRANSCRIPT => 'Mudei para Santos' })
      expect(read(message)).to be_nil
      expect(prompts.sole).to include('Customer: Mudei para Santos')
    end

    it 'gives up on an audio nobody transcribed without calling the AI', :aggregate_failures do
      message = audio(nil, ago: 90.seconds)

      expect(read(message)).to be_nil
      expect(prompts).to be_empty
      expect(CrmContactMemoryRead.last_id(conversation)).to eq(message.id)
    end

    it 'waits while another conversation of the same contact is being read' do
      says('Oi')
      key = format(Redis::Alfred::CRM_CONTACT_MEMORY_MUTEX, contact_id: contact.id)

      wait = nil
      Redis::LockManager.new.with_lock(key) { wait = read }

      expect([wait, prompts]).to eq([described_class::BUSY_WAIT, []])
    end

    it 'does not write in a contact that is not the one it read about', :aggregate_failures do
      other = create(:contact, account: account)
      says('Tenho uma padaria')
      allow(client).to receive(:chat) do
        conversation.update!(contact: other)
        answer({ op: 'add', kind: 'fact', note: 'Tem uma padaria.' })
      end

      read
      expect(CrmContactMemory.count).to eq(0)
    end

    it 'does not write in a contact joined to another person meanwhile' do
      says('Tenho uma padaria')
      allow(client).to receive(:chat) do
        contact.update!(typed_link_at: Crm::Ai::PersonProof::ALWAYS)
        answer({ op: 'add', kind: 'fact', note: 'Tem uma padaria.' })
      end

      read
      expect(CrmContactMemory.count).to eq(0)
    end

    it 'does not write in a contact anonymized meanwhile' do
      says('Tenho uma padaria')
      allow(client).to receive(:chat) do
        contact.update!(additional_attributes: { 'lgpd_anonymized_at' => Time.current.iso8601 })
        answer({ op: 'add', kind: 'fact', note: 'Tem uma padaria.' })
      end

      read
      expect(CrmContactMemory.count).to eq(0)
    end
  end

  describe 'when the AI does not answer' do
    before { says('Tenho uma padaria') }

    it 'tries again later when the provider asks to slow down, and what was read stays unread', :aggregate_failures do
      answers << failure('rate_limited')

      expect(read).to eq(described_class::SLOW_DOWN)
      expect(CrmContactMemoryRead.last_id(conversation)).to eq(0)
    end

    it 'leaves it for the next message in another failure', :aggregate_failures do
      answers << failure('timeout')

      expect(read).to be_nil
      expect(CrmContactMemoryRead.last_id(conversation)).to eq(0)
    end

    it 'never pays twice for messages that would fail again', :aggregate_failures do
      described_class::FAILS_AGAIN.each do |code|
        CrmContactMemoryRead.delete_all
        answers << failure(code)
        expect(read).to be_nil
        expect(CrmContactMemoryRead.last_id(conversation)).to eq(Message.last.id)
      end
    end

    it 'marks as read what the AI answered in a way nobody understands', :aggregate_failures do
      answers << Crm::Ai::Result.success(content: 'não sei', usage: nil)
      2.times { read }

      expect(prompts.size).to eq(1)
      expect(notes).to be_empty
    end

    it 'does not call a key refused a moment ago' do
      CrmAiProviderKey.sole.refused!('unauthorized')

      read
      expect(prompts).to be_empty
    end
  end

  describe 'who is read' do
    before { says('Tenho uma padaria') }

    def expect_not_read
      expect(read).to be_nil
      expect(prompts).to be_empty
    end

    it 'skips a conversation where who writes is not proven' do
      create(:contact_inbox, contact: contact, inbox: create(:inbox, account: account))
      expect_not_read
    end

    it 'skips a contact that may hold two people' do
      contact.update!(typed_link_at: Crm::Ai::PersonProof::ALWAYS)
      expect_not_read
    end

    it 'skips a group' do
      conversation.update!(group_chat: true)
      expect_not_read
    end

    it 'skips a contact the AI does not answer' do
      CrmContactAiBlock.block!(contact)
      expect_not_read
    end

    it 'skips a contact in the blacklist' do
      ContactBlacklist.add!(contact)
      expect_not_read
    end

    it 'skips an anonymized contact' do
      contact.update!(additional_attributes: { 'lgpd_anonymized_at' => Time.current.iso8601 })
      expect_not_read
    end

    it 'skips an account that turned it off, has AI off or no AI in the list', :aggregate_failures do
      setting = CrmAiSetting.find_by(account: account)
      [{ contact_memory_enabled: false }, { enabled: false }, { ai_chain: [] }].each do |change|
        before = setting.slice(*change.keys)
        setting.update!(change)
        expect(described_class.enabled?(account.reload)).to be(false)
        expect_not_read
        setting.update!(before)
      end
      expect(described_class.enabled?(account.reload)).to be(true)
    end

    it 'stops at the limit of the day', :aggregate_failures do
      stub_const("#{described_class}::DAILY_LIMIT", 1)
      usage = create_usage
      expect_not_read

      usage.update!(created_at: 25.hours.ago)
      read
      expect(prompts.size).to eq(1)
    end

    it 'skips a conversation where the customer never wrote' do
      conversation.messages.destroy_all
      says('Olá, tudo bem?', type: :outgoing)
      expect_not_read
    end

    def create_usage
      CrmAiUsage.create!(account: account, feature: described_class::FEATURE, provider: 'openai', model: 'gpt-6-luna', status: 'ok')
    end
  end

  describe '.provider_for' do
    it 'uses the AI of the list that costs less, without reserves', :aggregate_failures do
      key = CrmAiProviderKey.sole
      CrmAiSetting.find_by(account: account).update!(ai_chain: %w[gpt-6-sol gpt-6-luna].map do |model|
        { provider: 'openai', key_id: key.id, model: model }
      end)
      says('Oi')
      read

      expect(described_class.provider_for(account).model).to eq('gpt-6-luna')
      expect(Crm::Ai::Client).to have_received(:new)
        .with(hash_including(feature: 'contact_memory', reserves: false, provider: have_attributes(model: 'gpt-6-luna')))
    end

    it 'has nobody without a list' do
      CrmAiSetting.find_by(account: account).update!(ai_chain: [])
      expect(described_class.provider_for(account.reload)).to be_nil
    end
  end

  describe '.message_created!' do
    def queued?(message)
      described_class.message_created!(message)
      enqueued_jobs.any? { |job| job['job_class'] == 'Crm::Ai::ContactMemoryJob' && job['arguments'] == [conversation.id, message.id] }
    end

    it 'asks for a reading after a message of the customer or of the company, also one without a text', :aggregate_failures do
      expect(queued?(says('Oi'))).to be(true)
      expect(queued?(says('Olá', type: :outgoing))).to be(true)
      expect(queued?(audio)).to be(true)
    end

    it 'does not for a private note, an activity, a campaign, an imported message, an automatic email or a group', :aggregate_failures do
      expect(queued?(says('Nota', type: :outgoing, private: true))).to be(false)
      expect(queued?(says('Atribuída', type: :activity))).to be(false)
      expect(queued?(says('Promoção', type: :outgoing, additional_attributes: { campaign_id: 1 }))).to be(false)
      expect(queued?(says('Antiga', ago: 2.hours))).to be(false)
      expect(queued?(says('Férias').tap { |message| allow(message).to receive(:auto_reply_email?).and_return(true) })).to be(false)
      conversation.update!(group_chat: true)
      expect(queued?(Message.find(says('Oi grupo').id))).to be(false)
    end

    it 'does not in an account that turned it off' do
      CrmAiSetting.find_by(account: account).update!(contact_memory_enabled: false)
      expect(queued?(says('Oi'))).to be(false)
    end
  end
end
