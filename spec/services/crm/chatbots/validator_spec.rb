require 'rails_helper'

RSpec.describe Crm::Chatbots::Validator do
  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  def flow(*blocks, triggers: [{ 'type' => 'any_message' }])
    { 'triggers' => triggers, 'start' => blocks.first&.fetch('id'), 'blocks' => blocks }
  end

  def block(type, id = 'b1', **details)
    { 'id' => id, 'type' => type }.merge(details.stringify_keys)
  end

  def problems(flow)
    described_class.new(flow, account: account).errors.map { |problem| [problem[:block_id], problem[:message]] }
  end

  def text(key, **)
    I18n.t("crm_chatbots.errors.#{key}", **)
  end

  it 'accepts a flow with every kind of block' do
    create(:label, account: account, title: 'vip')
    create(:custom_attribute_definition, account: account, attribute_key: 'pedido', attribute_display_type: :number,
                                         attribute_model: :conversation_attribute)
    funnel = create(:crm_funnel, account: account)
    stage = funnel.stages.first || create(:crm_funnel_stage, funnel: funnel)
    chatbot = create(:crm_chatbot, account: account)
    blocks = [
      block('message', 'a', text: 'Oi {{contact.first_name}}', next: 'b'),
      block('menu', 'b', text: 'Escolha', failed_next: 'i',
                         options: [{ 'title' => 'Pedido', 'next' => 'c' }, { 'title' => 'Voltar', 'next' => 'a' }]),
      block('question', 'c', text: 'Qual?', answer_type: 'number', save_to: 'conversation.custom.pedido', max_attempts: 2, next: 'd'),
      block('condition', 'd', match: 'any', next: 'e', else_next: 'f',
                              rules: [{ 'type' => 'label', 'operator' => 'has', 'label' => 'vip' },
                                      { 'type' => 'field', 'operator' => 'greater', 'field' => 'conversation.custom.pedido', 'value' => 10 },
                                      { 'type' => 'business_hours', 'operator' => 'open' }]),
      block('action', 'e', next: 'f', actions: [{ 'type' => 'add_label', 'label' => 'vip' },
                                                { 'type' => 'set_field', 'field' => 'contact.name', 'value' => 'Ana' },
                                                { 'type' => 'move_stage', 'funnel_id' => funnel.id, 'stage_id' => stage.id },
                                                { 'type' => 'set_team', 'team_id' => create(:team, account: account).id },
                                                { 'type' => 'start_followup', 'followup_id' => create(:crm_followup_flow, account: account).id }]),
      block('wait', 'f', amount: 2, unit: 'hours', next: 'g', reply_next: 'h'),
      block('chatbot', 'g', chatbot_id: chatbot.id),
      block('ai', 'h', text: 'Vou te ajudar'),
      block('team', 'i', team_id: create(:team, account: account).id),
      block('end', 'j')
    ]

    expect(problems(flow(*blocks))).to eq([])
  end

  it 'asks for a first block and for when it starts' do
    expect(problems(flow)).to eq([[nil, text(:empty)]])
    expect(problems(flow(block('end'), triggers: []))).to eq([[nil, text(:no_trigger)]])
    expect(problems(flow(block('end')).merge('start' => 'x'))).to eq([[nil, text(:no_start)]])
    keyword = { 'type' => 'keyword', 'match' => 'contains', 'keywords' => ['!!'] }
    expect(problems(flow(block('end'), triggers: [keyword]))).to eq([[nil, text(:keywords, max: 60)]])
  end

  it 'points to the block of each problem', :aggregate_failures do
    expect(problems(flow(block('message', text: ' ')))).to eq([['b1', text(:text_blank)]])
    expect(problems(flow(block('message', text: 'Oi {{contact.custom.x}}')))).to eq([['b1', text(:variable, name: 'contact.custom.x')]])
    expect(problems(flow(block('message', text: 'Oi', next: 'x')))).to eq([['b1', text(:exit_missing)]])
    expect(problems(flow(block('menu', text: 'Oi', options: [])))).to eq([['b1', text(:options_count, max: 10)]])
    expect(problems(flow(block('menu', text: 'Oi', options: [{ 'title' => 'Sim' }, { 'title' => 'SIM' }])))).to eq([['b1', text(:option_repeated)]])
    expect(problems(flow(block('menu', text: 'Oi', options: [{ 'title' => 'a' * 25 }])))).to eq([['b1', text(:option_title, max: 24)]])
    expect(problems(flow(block('question', text: 'Oi', answer_type: 'text', save_to: 'contact.email')))).to eq([['b1', text(:field_type)]])
    expect(problems(flow(block('wait', amount: 31, unit: 'days')))).to eq([['b1', text(:wait)]])
    expect(problems(flow(block('action', actions: [{ 'type' => 'add_label', 'label' => 'x' }])))).to eq([['b1', text(:label)]])
    expect(problems(flow(block('condition', match: 'all', rules: [{ 'type' => 'field', 'operator' => 'equals', 'field' => 'contact.name' }]))))
      .to eq([['b1', text(:rule_value)]])
  end

  it 'refuses records of another account' do
    funnel = create(:crm_funnel, account: other_account)
    stage = funnel.stages.first || create(:crm_funnel_stage, funnel: funnel)
    move = { 'type' => 'move_stage', 'funnel_id' => funnel.id, 'stage_id' => stage.id }

    expect(problems(flow(block('team', team_id: create(:team, account: other_account).id)))).to eq([['b1', text(:team)]])
    expect(problems(flow(block('team', user_id: create(:user, account: other_account).id)))).to eq([['b1', text(:agent)]])
    expect(problems(flow(block('chatbot', chatbot_id: create(:crm_chatbot, account: other_account).id)))).to eq([['b1', text(:chatbot)]])
    expect(problems(flow(block('action', actions: [move])))).to eq([['b1', text(:stage)]])
    team = { 'type' => 'set_team', 'team_id' => create(:team, account: other_account).id }
    expect(problems(flow(block('action', actions: [team])))).to eq([['b1', text(:team)]])
    followup = { 'type' => 'start_followup', 'followup_id' => create(:crm_followup_flow, account: other_account).id }
    expect(problems(flow(block('action', actions: [followup])))).to eq([['b1', text(:followup)]])
  end

  it 'refuses a path that comes back without the customer choosing it' do
    round = flow(block('message', 'a', text: 'Oi', next: 'b'), block('wait', 'b', amount: 1, unit: 'hours', next: 'a'))
    expect(problems(round).map(&:last)).to eq([text(:loop)])

    options = [{ 'title' => 'De novo', 'next' => 'a' }]
    chosen = flow(block('message', 'a', text: 'Oi', next: 'b'), block('menu', 'b', text: 'Escolha', options: options))
    expect(problems(chosen)).to eq([])
  end

  it 'survives anything that is not a flow' do
    strange = [nil, 'x', [], {}, { 'blocks' => [1], 'triggers' => [] }, { 'blocks' => {}, 'triggers' => [] }, flow(block('virus')),
               flow(block('end'), block('end')), flow(block('end', 'id com espaço'))]
    strange.each { |item| expect(problems(item)).to eq([[nil, text(:shape)]]) }

    half = [block('menu'), block('menu', text: 3, options: [{}]), block('question', save_to: []), block('condition', rules: [{}], match: 'all'),
            block('action', actions: [{ 'type' => 'set_field', 'field' => {} }]), block('wait', amount: '2'), block('chatbot', chatbot_id: {}),
            block('team', team_id: 'x', user_id: [1]), block('message', text: 'Oi', next: { 'a' => 1 })]
    half.each { |item| expect(problems(flow(item)).pluck(0).uniq).to eq(['b1']), item.inspect }
  end

  it 'lets a half done flow be saved as a draft' do
    half = described_class.new(flow(block('menu', text: '')), account: account)
    expect(half.shape_errors).to eq([])
    expect(half.errors).not_to eq([])
  end
end
