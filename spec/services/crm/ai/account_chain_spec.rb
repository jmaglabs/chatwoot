# frozen_string_literal: true

require 'rails_helper'

# With the providers faked over HTTP (no paid call).
RSpec.describe Crm::Ai::AccountChain do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account) }
  let!(:first_key) { create(:crm_ai_provider_key, account: account, name: 'Loja', api_key: 'fixture-openai-first') }
  let!(:second_key) { create(:crm_ai_provider_key, account: account, name: 'Reserva', api_key: 'fixture-openai-second') }
  let!(:gemini_key) { create(:crm_ai_provider_key, account: account, provider: 'gemini', api_key: 'fixture-gemini-key-1') }
  let(:chain) { described_class.new(account) }

  def item(key, model)
    { provider: key.provider, key_id: key.id, model: model }
  end

  def save_chain(*items)
    setting.update!(ai_chain: items)
  end

  def models_of(candidates)
    candidates.map { |candidate| [candidate.key.id, candidate.model] }
  end

  describe 'who answers' do
    it 'has the main AI first and then the reserves, in the order of the account' do
      save_chain(item(second_key, 'gpt-6-luna'), item(gemini_key, 'gemini-3.5-flash-lite'))

      expect(chain.main).to have_attributes(provider: 'openai', model: 'gpt-6-luna', key: second_key)
      expect(models_of(chain.candidates(chain.main))).to eq([[second_key.id, 'gpt-6-luna'], [gemini_key.id, 'gemini-3.5-flash-lite']])
    end

    it 'puts the choice of the agent before the list, without repeating it' do
      save_chain(item(gemini_key, 'gemini-3.5-flash-lite'), item(first_key, 'gpt-6-luna'))
      own = create(:crm_ai_agent, account: account, provider: 'openai', model: 'gpt-6-luna')

      candidates = chain.candidates(Crm::Ai::AccountProvider.for_agent(own))

      expect(models_of(candidates)).to eq([[first_key.id, 'gpt-6-luna'], [gemini_key.id, 'gemini-3.5-flash-lite']])
    end

    it 'skips a key refused a moment ago, but not when it is the only one' do
      save_chain(item(first_key, 'gpt-6-luna'), item(gemini_key, 'gemini-3.5-flash-lite'))
      first_key.refused!('unauthorized')
      expect(models_of(chain.candidates(chain.main))).to eq([[gemini_key.id, 'gemini-3.5-flash-lite']])

      gemini_key.refused!('payment_required')
      expect(described_class.new(account).candidates(chain.main).size).to eq(2)

      travel_to(11.minutes.from_now) { expect(models_of(described_class.new(account).candidates(chain.main)).size).to eq(2) }
    end

    it 'tells which one costs less for a call, whatever its place', :aggregate_failures do
      save_chain(item(first_key, 'gpt-6-sol'), item(second_key, 'gpt-6-luna'))
      size = { input_tokens: 1_500, output_tokens: 150 }

      expect(chain.cheapest(**size)).to have_attributes(model: 'gpt-6-luna', key: second_key)

      save_chain
      expect(described_class.new(account.reload).cheapest(**size)).to be_nil
    end

    it 'has no main AI nor reserve in an account without a list' do
      expect(chain.main).to be_nil
      expect(chain.candidates(Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna')).size).to eq(1)
    end

    it 'leaves out an OpenRouter key that is turned off' do
      router = create(:crm_ai_voice_key, account: account, provider: 'openrouter')
      save_chain(item(router, 'openai/gpt-6-luna'), item(first_key, 'gpt-6-luna'))
      router.update!(enabled: false)

      expect(chain.main.key).to eq(first_key)
    end

    it 'never takes a key of another account' do
      foreign = create(:crm_ai_provider_key, provider: 'gemini')
      setting.update_columns(ai_chain: [item(foreign, 'gemini-3.5-flash-lite')]) # rubocop:disable Rails/SkipsModelValidations

      expect(chain.main).to be_nil
    end
  end

  describe 'Crm::Ai::AccountProvider with several keys' do
    it 'uses the key of the provider that is in the list, else the first one saved' do
      expect(Crm::Ai::AccountProvider.key_for(account, 'openai')).to eq(first_key)

      save_chain(item(gemini_key, 'gemini-3.5-flash-lite'), item(second_key, 'gpt-6-luna'))

      expect(Crm::Ai::AccountProvider.key_for(account, 'openai')).to eq(second_key)
    end

    it 'uses the key saved in the list with that model, also in the analysis of many conversations' do
      save_chain(item(first_key, 'gpt-6-luna'), item(second_key, 'gpt-6-sol'))
      own = create(:crm_ai_agent, account: account, provider: 'openai', model: 'gpt-6-sol')
      choice = Crm::Ai::PendingAnalysisTargets.choice(account, provider: 'openai', model: 'gpt-6-sol')

      expect([choice, Crm::Ai::AccountProvider.for_agent(own)].map(&:key)).to eq([second_key, second_key])
    end

    it 'gives the main AI to who chose it, and to who lost its own key' do
      save_chain(item(gemini_key, 'gemini-3.5-flash-lite'))
      follower = create(:crm_ai_agent, account: account, provider: 'account', model: 'gpt-6-luna')
      lost = create(:crm_ai_agent, account: account)
      [first_key, second_key].each(&:destroy!)

      expect(follower.reload).to have_attributes(provider: 'account', model: nil)
      expect([follower, lost].map { |agent| Crm::Ai::AccountProvider.for_agent(agent).key }).to eq([gemini_key, gemini_key])
      expect(Crm::Ai::Readiness.new(account).ready?(lost)).to be(true)
    end

    it 'gives the main AI to the Equipe de IA and to AI without an agent, whatever they had chosen before' do
      setting.update_columns(agentless_provider: 'openai', agentless_model: 'gpt-6-sol') # rubocop:disable Rails/SkipsModelValidations
      save_chain(item(gemini_key, 'gemini-3.5-flash-lite'), item(first_key, 'gpt-6-luna'))
      create(:crm_ai_agent, account: account, provider: 'openai', model: 'gpt-6-sol')

      main = { provider: 'gemini', model: 'gemini-3.5-flash-lite', key: gemini_key }
      expect(Crm::Ai::AccountProvider.without_agent(account.reload)).to have_attributes(main)
      expect(Crm::AiTeam.provider_for(account)).to have_attributes(main)
      expect(Crm::AiTeam.client(account).provider).to have_attributes(main)
    end

    it 'keeps them off without a main AI, even with an old choice of their own and an agent that works' do
      setting.update_columns(agentless_provider: 'openai', agentless_model: 'gpt-6-luna') # rubocop:disable Rails/SkipsModelValidations
      create(:crm_ai_agent, account: account)

      expect(Crm::Ai::AccountProvider.without_agent(account.reload)).not_to be_configured
      expect(Crm::AiTeam.provider_for(account)).to be_nil
    end
  end

  describe 'the calls' do
    let(:openai_url) { 'https://api.openai.com/v1/responses' }
    let(:gemini_url) { %r{\Ahttps://generativelanguage\.googleapis\.com/.*gemini-3\.5-flash-lite} }
    let(:agent) { create(:crm_ai_agent, account: account, provider: 'account') }
    let(:client) { Crm::Ai::Client.new(account: account, feature: 'agent', agent: agent) }

    before { save_chain(item(first_key, 'gpt-6-luna'), item(second_key, 'gpt-6-luna'), item(gemini_key, 'gemini-3.5-flash-lite')) }

    around do |example|
      WebMock.disable_net_connect!
      example.run
    ensure
      WebMock.disable_net_connect!(allow_localhost: true)
    end

    def stub_openai(key, status, body)
      stub_request(:post, %r{\Ahttps://api\.openai\.com/v1/}).with(headers: { 'Authorization' => "Bearer #{key.api_key}" })
                                                             .to_return(status: status, body: body.to_json,
                                                                        headers: { 'Content-Type' => 'application/json' })
    end

    def stub_gemini(text)
      body = { candidates: [{ content: { role: 'model', parts: [{ text: text }] }, finishReason: 'STOP' }],
               usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 5 } }
      stub_request(:post, gemini_url).to_return(status: 200, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
    end

    it 'goes down the list until one answers, with a usage row for each try, and tells which keys were refused' do
      stub_openai(first_key, 401, error: { message: 'Incorrect API key' })
      stub_openai(second_key, 429, error: { message: 'You exceeded your quota', code: 'insufficient_quota' })
      stub_gemini('Olá!')

      result = client.chat(prompt: 'Oi')

      expect(result).to have_attributes(ok?: true, content: 'Olá!')
      expect(CrmAiUsage.order(:id).pluck(:provider, :status, :error_code)).to eq(
        [%w[openai error unauthorized], %w[openai error payment_required], ['gemini', 'ok', nil]]
      )
      expect([first_key, second_key].map { |key| key.reload.last_error_code }).to eq(%w[unauthorized payment_required])
    end

    it 'goes straight to the reserve while the main key rests, and back to it after a good test' do
      first_key.refused!('unauthorized')
      second_key.refused!('unauthorized')
      refused = stub_openai(first_key, 401, error: { message: 'Incorrect API key' })
      stub_gemini('Olá!')

      expect(client.chat(prompt: 'Oi')).to be_ok
      expect(refused).not_to have_been_requested

      first_key.works!
      expect(described_class.new(account).candidates(chain.main).first.key).to eq(first_key)
    end

    it 'gives the failure that may pass when no AI answers, and a refused one only when every key was refused' do
      stub_openai(first_key, 429, error: { message: 'slow down' })
      stub_openai(second_key, 401, error: { message: 'Incorrect API key' })
      stub_request(:post, gemini_url).to_return(status: 401, body: { error: { message: 'bad key' } }.to_json,
                                                headers: { 'Content-Type' => 'application/json' })
      expect(client.chat(prompt: 'Oi')).to have_attributes(error_code: 'rate_limited', refused?: false)

      stub_openai(first_key, 401, error: { message: 'Incorrect API key' })
      CrmAiProviderKey.find_each(&:works!)
      expect(Crm::Ai::Client.new(account: account, feature: 'agent', agent: agent).chat(prompt: 'Oi')).to be_refused
    end

    it 'answers the Equipe de IA and AI without an agent with the main AI, then with the reserves' do
      stub_openai(first_key, 401, error: { message: 'Incorrect API key' })
      stub_openai(second_key, 429, error: { message: 'You exceeded your quota', code: 'insufficient_quota' })
      stub_gemini('Olá!')

      clients = [Crm::AiTeam.client(account), *%w[reply_suggestion label_suggestion self_learning].map do |feature|
        Crm::Ai::Client.new(account: account, feature: feature)
      end]
      expect(clients.map { |one| one.chat(prompt: 'Oi').content }).to eq(['Olá!'] * 4)
      expect(CrmAiUsage.order(:id).limit(3).pluck(:feature, :provider, :status)).to eq(
        [%w[ai_team openai error], %w[ai_team openai error], %w[ai_team gemini ok]]
      )
    end

    it 'calls nobody while AI is off for the account, not even a reserve' do
      asked = stub_request(:any, /./)
      setting.update!(enabled: false)

      results = [Crm::AiTeam.client(account.reload), Crm::Ai::Client.new(account: account, feature: 'faq_answer'), client]
      expect(results.map { |one| one.chat(prompt: 'Oi').blocked_reason }).to eq([:disabled] * 3)
      expect(asked).not_to have_been_requested
    end

    it 'never answers for AI that was left without a provider' do
      asked = stub_request(:any, /./)
      agent.update_columns(provider: nil, model: nil) # rubocop:disable Rails/SkipsModelValidations
      save_chain
      audio = Crm::Ai::AudioFile.new(file_fixture('audio/tone.ogg').binread)

      results = [Crm::Ai::Client.new(account: account, feature: 'faq_answer').chat(prompt: 'Oi'), client.chat(prompt: 'Oi'),
                 Crm::Ai::Transcriber.new(account: account, agent: agent).call(audio)]

      expect(results.map(&:blocked_reason)).to eq([:provider_missing] * 3)
      expect(asked).not_to have_been_requested
      expect(CrmAiUsage.distinct.pluck(:status)).to eq(['blocked_provider'])
    end
  end

  describe 'the list saved by the account' do
    def problem(*items)
      setting.reload.ai_chain = items
      setting.valid? ? nil : setting.errors[:ai_chain].first
    end

    def text(code, **)
      I18n.t("crm_ai_settings.errors.#{code}", **)
    end

    it 'refuses what could not answer' do
      foreign = create(:crm_ai_provider_key)
      luna = item(first_key, 'gpt-6-luna')

      expect(problem(luna, item(first_key, 'gpt-6-sol'))).to be_nil
      expect(problem(luna, luna)).to eq(text(:ai_chain_repeated))
      expect(problem(item(foreign, 'gpt-6-luna'))).to eq(text(:ai_chain_key_gone))
      expect(problem(item(first_key, ' '))).to eq(text(:ai_chain_model_blank))
      expect(problem(item(first_key, 'gemini-3.5-flash-lite'))).to eq(text(:model_of_other_provider))
      expect(problem(*Array.new(11) { |index| item(first_key, "gpt-6-luna-#{index}") })).to eq(text(:ai_chain_too_long, count: 10))
    end

    it 'forgets a key that was removed' do
      save_chain(item(first_key, 'gpt-6-luna'), item(gemini_key, 'gemini-3.5-flash-lite'))

      first_key.destroy!

      expect(setting.reload.ai_chain).to eq([item(gemini_key, 'gemini-3.5-flash-lite').stringify_keys])
    end
  end

  describe Crm::Ai::UseAccountAi do
    it 'puts agents, their drafts and routers on the main AI, with a version for each agent' do
      save_chain(item(gemini_key, 'gemini-3.5-flash-lite'))
      agent = create(:crm_ai_agent, account: account)
      agent.update!(draft: agent.attributes.slice('name', 'provider', 'model').merge('instructions' => 'Rascunho'))
      router = create(:crm_ai_router, account: account)
      foreign = create(:crm_ai_agent)

      described_class.new(account, user: create(:user, account: account)).perform

      expect(agent.reload).to have_attributes(provider: 'account', model: nil,
                                              draft: include('provider' => 'account', 'model' => nil, 'instructions' => 'Rascunho'))
      expect(agent.versions.order(:id).last.source).to eq('account_ai')
      expect(router.reload).to have_attributes(provider: 'account', model: nil)
      expect(setting.reload).to have_attributes(default_agent_provider: 'account')
      expect(foreign.reload.provider).to eq('openai')
    end
  end
end
