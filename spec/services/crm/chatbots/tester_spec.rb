require 'rails_helper'

RSpec.describe Crm::Chatbots::Tester do
  let(:account) { create(:account) }
  let(:chatbot) { create(:crm_chatbot, account: account) }
  let(:flow) do
    {
      'triggers' => [{ 'type' => 'any_message' }], 'start' => 'oi',
      'blocks' => [
        { 'id' => 'oi', 'type' => 'message', 'text' => 'Oi, {{contact.first_name}}!', 'next' => 'menu' },
        { 'id' => 'menu', 'type' => 'menu', 'text' => 'Como posso ajudar?', 'max_attempts' => 2,
          'options' => [{ 'title' => 'Vendas', 'next' => 'nome' }, { 'title' => 'Suporte', 'next' => 'equipe' }], 'failed_next' => 'equipe' },
        { 'id' => 'nome', 'type' => 'question', 'text' => 'Qual o seu nome?', 'answer_type' => 'text', 'save_to' => 'contact.name', 'next' => 'tag' },
        { 'id' => 'tag', 'type' => 'action', 'actions' => [{ 'type' => 'add_label', 'label' => 'vendas' }], 'next' => 'pausa' },
        { 'id' => 'pausa', 'type' => 'wait', 'amount' => 2, 'unit' => 'hours', 'next' => 'tem' },
        { 'id' => 'tem', 'type' => 'condition', 'match' => 'all', 'rules' => [{ 'type' => 'label', 'operator' => 'has', 'label' => 'vendas' }],
          'next' => 'fim', 'else_next' => 'equipe' },
        { 'id' => 'fim', 'type' => 'end', 'text' => 'Obrigado, {{contact.first_name}}!' },
        { 'id' => 'equipe', 'type' => 'team', 'text' => 'Vou chamar alguém.' }
      ]
    }
  end

  def step(event, state, text = nil)
    described_class.new(chatbot, flow: flow, state: state).call(event, text: text)
  end

  it 'walks the flow without sending or changing anything', :aggregate_failures do
    first = step('start', nil)
    expect(first[:messages]).to eq([{ text: 'Oi, {{contact.first_name}}!' }, { text: 'Como posso ajudar?', options: %w[Vendas Suporte] }])
    expect(first).to include(block_id: 'menu', outcome: { kind: 'waiting', phase: 'asked', wake_at: anything })

    asked = step('reply', first[:state], '1')
    expect(asked[:messages]).to eq([{ text: 'Qual o seu nome?' }])

    named = step('reply', asked[:state], 'Maria Souza')
    expect(named[:notes]).to eq(['contact.name = Maria Souza', 'Label added: vendas'])
    expect(named).to include(block_id: 'pausa', outcome: include(phase: 'paused'))

    finished = step('wake', named[:state])
    expect(finished[:messages]).to eq([{ text: 'Obrigado, Maria!' }])
    expect(finished).to include(state: nil, outcome: { kind: 'completed' })

    expect(Message.count + Conversation.count + Contact.count + CrmOutboundMessage.count).to eq(0)
  end

  it 'notes the team and the follow-up without starting it' do
    team = create(:team, account: account, name: 'vendas')
    followup = create(:crm_followup_flow, :active, account: account, name: 'Retomar')
    flow['blocks'][3]['actions'] = [{ 'type' => 'set_team', 'team_id' => team.id }, { 'type' => 'start_followup', 'followup_id' => followup.id }]

    asked = step('reply', step('start', nil)[:state], '1')
    named = step('reply', asked[:state], 'Maria')
    expect(named[:notes]).to eq(['contact.name = Maria', 'Team: vendas', 'Follow-up started: Retomar'])
    expect(CrmFollowupRun.count).to eq(0)
  end

  it 'repeats the menu and gives up after the attempts' do
    first = step('start', nil)
    again = step('reply', first[:state], 'hein?')
    expect(again[:messages]).to eq([{ text: I18n.t('crm_chatbots.not_understood.menu'), options: %w[Vendas Suporte] }])

    team = create(:team, account: account)
    flow['blocks'].last['team_id'] = team.id
    out = step('reply', again[:state], 'nada')
    expect(out).to include(state: nil, outcome: { kind: 'to_human', team: team.name }, messages: [{ text: 'Vou chamar alguém.' }])
  end

  it 'stops a flow that would never end' do
    flow['blocks'] = [{ 'id' => 'a', 'type' => 'message', 'text' => 'oi', 'next' => 'a' }]
    flow['start'] = 'a'

    expect(step('start', nil)).to include(outcome: include(kind: 'failed'), state: nil)
  end

  it 'refuses an unknown step or a missing answer' do
    expect { step('jump', nil) }.to raise_error(described_class::Invalid)
    expect { step('reply', step('start', nil)[:state], '') }.to raise_error(described_class::Invalid)
  end

  it 'asks to start again when the flow changed under the test', :aggregate_failures do
    waiting = step('start', nil)[:state]
    flow['blocks'].reject! { |block| block['id'] == 'menu' }
    flow['blocks'].first['next'] = 'fim'

    expect { step('reply', waiting, '1') }.to raise_error(described_class::Invalid)
    expect { step('wake', waiting) }.to raise_error(described_class::Invalid)

    flow['blocks'] << { 'id' => 'menu', 'type' => 'message', 'text' => 'Agora é mensagem', 'next' => 'fim' }
    expect { step('reply', waiting, '1') }.to raise_error(described_class::Invalid)
  end

  it 'refuses a state the test did not give', :aggregate_failures do
    waiting = step('start', nil)[:state]

    [nil, {}, { 'engine' => 'x' }, { 'engine' => waiting['engine'].merge('phase' => 'other') },
     { 'engine' => waiting['engine'].merge('block' => %w[menu]) }].each do |state|
      expect { step('reply', state, '1') }.to raise_error(described_class::Invalid)
    end
  end

  it 'shows the file of a message by its name' do
    flow['blocks'][0] = flow['blocks'][0].merge('text' => '', 'media' => { 'blob_id' => 1, 'file_type' => 'image', 'name' => 'menu.png' },
                                                'whatsapp_template' => { 'inbox_id' => 1 })
    expect(step('start', nil)[:messages].first).to eq(media: { 'name' => 'menu.png', 'file_type' => 'image' })
  end
end
