require 'rails_helper'
require Rails.root.join('db/migrate/20270129100000_move_voice_replies_off_openai')

RSpec.describe MoveVoiceRepliesOffOpenai do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  # Written past the model, which would already turn OpenAI off.
  def write(agent, **columns)
    agent.update_columns(**columns) # rubocop:disable Rails/SkipsModelValidations
  end

  def agent_on_openai(account)
    create(:crm_ai_agent, account: account).tap do |agent|
      write(agent, voice_reply: 'always', voice_provider: 'openai', voice_id: 'nova', voice_speed: 1.1,
                   draft: { 'name' => 'Rascunho', 'voice_reply' => 'when_audio', 'voice_provider' => 'openai',
                            'voice_id' => 'alloy', 'voice_speed' => 0.9 })
    end
  end

  def migrate
    ActiveRecord::Migration.suppress_messages { described_class.new.up }
  end

  it 'moves the agents to ElevenLabs when the account has a key there, else turns the audio off' do
    create(:crm_ai_voice_key, account: account, provider: 'elevenlabs')
    create(:crm_ai_voice_key, account: other_account, provider: 'elevenlabs', enabled: false)
    moved = agent_on_openai(account)
    turned_off = agent_on_openai(other_account)

    2.times { migrate }

    expect(moved.reload).to have_attributes(voice_reply: 'always', voice_provider: 'elevenlabs', voice_id: nil, voice_speed: 1.1)
    expect(moved.draft).to include('name' => 'Rascunho', 'voice_reply' => 'when_audio', 'voice_provider' => 'elevenlabs',
                                   'voice_id' => nil, 'voice_speed' => 0.9)
    expect(turned_off.reload).to have_attributes(voice_reply: 'off', voice_provider: nil, voice_id: nil, voice_speed: nil)
    expect(turned_off.draft).to include('name' => 'Rascunho', 'voice_reply' => 'off', 'voice_provider' => nil,
                                        'voice_id' => nil, 'voice_speed' => nil)
  end

  it 'leaves the other voices and the agents without a draft as they are' do
    agent = create(:crm_ai_agent, account: account)
    write(agent, voice_reply: 'always', voice_provider: 'deepgram', voice_id: 'flux-bruno-pt',
                 draft: { 'voice_provider' => 'inworld', 'voice_id' => 'Lucas' })
    blank = create(:crm_ai_agent, account: account)

    migrate

    expect(agent.reload).to have_attributes(voice_reply: 'always', voice_provider: 'deepgram', voice_id: 'flux-bruno-pt',
                                            draft: { 'voice_provider' => 'inworld', 'voice_id' => 'Lucas' })
    expect(blank.reload.draft).to eq(blank.draft)
  end
end
